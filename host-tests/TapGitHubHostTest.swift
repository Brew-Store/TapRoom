// TapGitHubHostTest.swift
//
// Taproom v1.0.0 — GitHub request building, response parsing,
// error mapping, and the full publish flow against a fake
// transport. NO real GitHub calls. Foundation only.

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

var passed = 0
var failed = 0
var total = 0

func check(_ label: String, _ condition: @autoclosure () -> Bool) {
    total += 1
    if condition() { passed += 1 } else {
        failed += 1
        print("FAIL: \(label)")
    }
}
func checkEqual<T: Equatable>(_ label: String, _ actual: T, _ expected: T) {
    total += 1
    if actual == expected { passed += 1 } else {
        failed += 1
        print("FAIL: \(label) — expected \(expected), got \(actual)")
    }
}

let token = "test-token-not-real"

// MARK: - Request building

let userReq = TapGitHub.userRequest(token: token)
checkEqual("user request method", userReq.httpMethod, "GET")
checkEqual("user request URL", userReq.url?.absoluteString,
           "https://api.github.com/user")
checkEqual("auth header", userReq.value(forHTTPHeaderField: "Authorization"),
           "Bearer \(token)")
checkEqual("accept header", userReq.value(forHTTPHeaderField: "Accept"),
           "application/vnd.github+json")
check("api version header present",
      userReq.value(forHTTPHeaderField: "X-GitHub-Api-Version") != nil)

let repoReq = TapGitHub.repoRequest(owner: "octo cat", repo: "my-repo",
                                    token: token)
checkEqual("repo request escapes owner", repoReq.url?.absoluteString,
           "https://api.github.com/repos/octo%20cat/my-repo")

let createReq = TapGitHub.createRepoRequest(name: "new-repo",
                                            description: "desc", token: token)
checkEqual("create repo method", createReq.httpMethod, "POST")
checkEqual("create repo URL", createReq.url?.absoluteString,
           "https://api.github.com/user/repos")
let createBody = (try? JSONSerialization.jsonObject(
    with: createReq.httpBody ?? Data())) as? [String: Any]
checkEqual("create repo name", createBody?["name"] as? String, "new-repo")
checkEqual("create repo public", createBody?["private"] as? Bool, false)
checkEqual("create repo auto_init", createBody?["auto_init"] as? Bool, true)

let putCreate = TapGitHub.putContentsRequest(
    owner: "o", repo: "r", path: "source.json",
    data: Data("hello".utf8), message: "msg", sha: nil, token: token)
checkEqual("put method", putCreate.httpMethod, "PUT")
checkEqual("put URL", putCreate.url?.absoluteString,
           "https://api.github.com/repos/o/r/contents/source.json")
let putBody = (try? JSONSerialization.jsonObject(
    with: putCreate.httpBody ?? Data())) as? [String: Any]
checkEqual("put content base64", putBody?["content"] as? String,
           Data("hello".utf8).base64EncodedString())
checkEqual("put message", putBody?["message"] as? String, "msg")
check("put create has no sha", putBody?["sha"] == nil)

let putUpdate = TapGitHub.putContentsRequest(
    owner: "o", repo: "r", path: "icons/a.png",
    data: Data([1, 2, 3]), message: "msg", sha: "abc123", token: token)
let putUpdateBody = (try? JSONSerialization.jsonObject(
    with: putUpdate.httpBody ?? Data())) as? [String: Any]
checkEqual("put update carries sha", putUpdateBody?["sha"] as? String, "abc123")
checkEqual("put icon path", putUpdate.url?.absoluteString,
           "https://api.github.com/repos/o/r/contents/icons/a.png")

checkEqual("raw URL form",
           TapGitHub.rawURL(owner: "o", repo: "r", branch: "main",
                            path: "source.json"),
           "https://raw.githubusercontent.com/o/r/main/source.json")

// MARK: - Response parsing

checkEqual("parse login",
           TapGitHub.parseLogin(data: Data("{\"login\":\"octocat\"}".utf8)),
           "octocat")
check("parse login garbage nil",
      TapGitHub.parseLogin(data: Data("nope".utf8)) == nil)

let repoInfo = TapGitHub.parseRepo(data: Data("""
{"full_name":"octocat/my-repo","default_branch":"main",
 "html_url":"https://github.com/octocat/my-repo"}
""".utf8))
checkEqual("parse repo full name", repoInfo?.fullName, "octocat/my-repo")
checkEqual("parse repo branch", repoInfo?.defaultBranch, "main")

checkEqual("parse contents sha",
           TapGitHub.parseContentsSHA(data: Data("{\"sha\":\"deadbeef\"}".utf8)),
           "deadbeef")
checkEqual("parse put download_url",
           TapGitHub.parsePutDownloadURL(data: Data("""
{"content":{"download_url":"https://raw.githubusercontent.com/o/r/main/source.json"}}
""".utf8)),
           "https://raw.githubusercontent.com/o/r/main/source.json")

checkEqual("parse put sha",
           TapGitHub.parsePutSHA(data: Data(
            "{\"content\":{\"sha\":\"newsha\"}}".utf8)),
           "newsha")
let wrappedBase64 = Data("{\"a\":1}".utf8).base64EncodedString()
checkEqual("parse contents content (newline-wrapped base64)",
           TapGitHub.parseContentsContent(data: Data(
            "{\"sha\":\"s\",\"content\":\"\(wrappedBase64.prefix(4))\\n\(wrappedBase64.dropFirst(4))\"}".utf8)),
           Data("{\"a\":1}".utf8))
check("parse contents content absent nil",
      TapGitHub.parseContentsContent(
        data: Data("{\"sha\":\"s\"}".utf8)) == nil)
checkEqual("escape path keeps slashes, escapes spaces",
           TapGitHub.escapePath("icons/my icon.png"),
           "icons/my%20icon.png")

// MARK: - Error mapping

check("401 mentions token scope",
      TapGitHub.errorMessage(status: 401, data: Data()).contains("repo"))
check("403 rate limit",
      TapGitHub.errorMessage(
        status: 403,
        data: Data("{\"message\":\"API rate limit exceeded\"}".utf8))
        .contains("rate-limited"))
check("403 names Contents write permission",
      TapGitHub.errorMessage(
        status: 403,
        data: Data("{\"message\":\"Resource not accessible by personal access token\"}".utf8))
        .contains("Contents: Read and write"))
check("404 plain",
      TapGitHub.errorMessage(status: 404, data: Data()).contains("could not find"))
check("422 includes api message",
      TapGitHub.errorMessage(
        status: 422,
        data: Data("{\"message\":\"name already exists\"}".utf8))
        .contains("name already exists"))

// MARK: - Publish flow with a fake transport

/// Records requests and answers from a script keyed by
/// "METHOD path-suffix". `queues` answers are consumed in
/// order first (for retry / verify sequences), then `script`.
final class FakeGitHub {
    var requests: [(method: String, url: String, body: [String: Any]?)] = []
    var script: [String: (Int, String)] = [:]
    var queues: [String: [(Int, String)]] = [:]

    func transport(_ request: URLRequest) async throws -> (Data, Int) {
        let method = request.httpMethod ?? "GET"
        let url = request.url?.absoluteString ?? ""
        let body = request.httpBody.flatMap {
            (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any]
        }
        requests.append((method, url, body))
        for key in Array(queues.keys) {
            let parts = key.split(separator: " ", maxSplits: 1).map(String.init)
            if parts.count == 2, parts[0] == method, url.hasSuffix(parts[1]),
               var queue = queues[key], !queue.isEmpty {
                let answer = queue.removeFirst()
                queues[key] = queue
                return (Data(answer.1.utf8), answer.0)
            }
        }
        for (key, answer) in script {
            let parts = key.split(separator: " ", maxSplits: 1).map(String.init)
            if parts.count == 2, parts[0] == method, url.hasSuffix(parts[1]) {
                return (Data(answer.1.utf8), answer.0)
            }
        }
        return (Data("{\"message\":\"Not Found\"}".utf8), 404)
    }

    func count(_ method: String, containing needle: String) -> Int {
        requests.filter { $0.method == method && $0.url.contains(needle) }
            .count
    }
}

final class DelayBox { var delays: [Double] = [] }

/// Client wired to the fake with instant, recorded retries.
func makeClient(_ fake: FakeGitHub,
                _ box: DelayBox = DelayBox()) -> TapGitHubClient {
    TapGitHubClient(transport: fake.transport,
                    sleep: { box.delays.append($0) })
}

func fixtureProject() -> TapProject {
    var app = TapApp()
    app.name = "Pub App"
    app.bundleID = "com.example.pubapp"
    app.version = "1.0"
    app.downloadURL = "https://example.com/pubapp.ipa"
    app.iconFileName = "ICON1.png"
    var project = TapProject()
    project.title = "Pub Repo"
    project.identifier = "com.example.pubrepo"
    project.apps = [app]
    return project
}

func runAsync(_ work: @escaping () async -> Void) {
    let semaphore = DispatchSemaphore(value: 0)
    Task {
        await work()
        semaphore.signal()
    }
    semaphore.wait()
}

// Existing repo, existing source.json (update with SHA), new icon.
runAsync {
    let fake = FakeGitHub()
    fake.script = [
        "GET /user": (200, "{\"login\":\"octocat\"}"),
        "GET /repos/octocat/my-repo": (200,
            "{\"full_name\":\"octocat/my-repo\",\"default_branch\":\"main\"}"),
        "GET /contents/icons/ICON1.png": (404, "{\"message\":\"Not Found\"}"),
        "PUT /contents/icons/ICON1.png": (201, "{\"content\":{\"sha\":\"iconsha\"}}"),
        "PUT /contents/source.json": (200, "{\"content\":{\"sha\":\"newsha\"}}"),
    ]
    // Pre-write SHA check sees the old blob; the verification
    // read-back sees the new one.
    fake.queues["GET /contents/source.json"] = [
        (200, "{\"sha\":\"oldsha\"}"),
        (200, "{\"sha\":\"newsha\"}"),
    ]
    let client = makeClient(fake)
    do {
        let result = try await client.publish(
            project: fixtureProject(), owner: "octocat", repo: "my-repo",
            iconFiles: [("ICON1.png", Data([9, 9, 9]))], token: token)
        checkEqual("publish returns raw URL", result.url,
                   "https://raw.githubusercontent.com/octocat/my-repo/main/source.json")
        check("clean publish has no warnings", result.warnings.isEmpty)
        let order = fake.requests.map { "\($0.method) \($0.url)" }
        let iconPut = order.firstIndex { $0.contains("PUT") && $0.contains("icons/") }
        let jsonPut = order.firstIndex { $0.contains("PUT") && $0.contains("source.json") }
        check("icon uploaded before source.json",
              iconPut != nil && jsonPut != nil && iconPut! < jsonPut!)
        let jsonRequest = fake.requests.first {
            $0.method == "PUT" && $0.url.contains("source.json")
        }
        checkEqual("source.json update carries old SHA",
                   jsonRequest?.body?["sha"] as? String, "oldsha")
        let sentJSON = (jsonRequest?.body?["content"] as? String)
            .flatMap { Data(base64Encoded: $0) }
            .flatMap { String(data: $0, encoding: .utf8) } ?? ""
        check("published JSON has hosted icon URL rewritten",
              sentJSON.contains(
                "https://raw.githubusercontent.com/octocat/my-repo/main/icons/ICON1.png"))
        check("published JSON is BrewStore native",
              sentJSON.contains("\"bruStoreVersion\""))
    } catch {
        check("publish to existing repo succeeds (\(error))", false)
    }
}

// Repo does not exist under own account: created, then published.
runAsync {
    let fake = FakeGitHub()
    fake.script = [
        "GET /user": (200, "{\"login\":\"octocat\"}"),
        "GET /repos/octocat/brand-new": (404, "{\"message\":\"Not Found\"}"),
        "POST /user/repos": (201,
            "{\"full_name\":\"octocat/brand-new\",\"default_branch\":\"main\"}"),
        "PUT /contents/source.json": (201, "{\"content\":{\"sha\":\"newsha\"}}"),
    ]
    fake.queues["GET /contents/source.json"] = [
        (404, "{\"message\":\"Not Found\"}"),
        (200, "{\"sha\":\"newsha\"}"),
    ]
    let client = makeClient(fake)
    do {
        let result = try await client.publish(
            project: fixtureProject(), owner: "octocat", repo: "brand-new",
            iconFiles: [], token: token)
        checkEqual("create-then-publish raw URL", result.url,
                   "https://raw.githubusercontent.com/octocat/brand-new/main/source.json")
        check("repo was created",
              fake.requests.contains { $0.method == "POST" })
        let jsonRequest = fake.requests.first {
            $0.method == "PUT" && $0.url.contains("source.json")
        }
        check("new source.json has no SHA", jsonRequest?.body?["sha"] == nil)
    } catch {
        check("create-then-publish succeeds (\(error))", false)
    }
}

// Repo missing under someone else's account: plain refusal.
runAsync {
    let fake = FakeGitHub()
    fake.script = [
        "GET /user": (200, "{\"login\":\"octocat\"}"),
        "GET /repos/someoneelse/their-repo": (404, "{\"message\":\"Not Found\"}"),
    ]
    let client = TapGitHubClient(transport: fake.transport)
    do {
        _ = try await client.publish(
            project: fixtureProject(), owner: "someoneelse",
            repo: "their-repo", iconFiles: [], token: token)
        check("other-owner missing repo refused", false)
    } catch {
        check("other-owner missing repo refused plainly",
              "\(error)".contains("only create repos under your own account"))
    }
}

// Bad token: plain auth message, nothing uploaded.
runAsync {
    let fake = FakeGitHub()
    fake.script = ["GET /user": (401, "{\"message\":\"Bad credentials\"}")]
    let client = TapGitHubClient(transport: fake.transport)
    do {
        _ = try await client.publish(
            project: fixtureProject(), owner: "octocat", repo: "my-repo",
            iconFiles: [], token: token)
        check("bad token refused", false)
    } catch {
        check("bad token message mentions scope",
              "\(error)".contains("repo"))
        check("bad token: no uploads attempted",
              !fake.requests.contains { $0.method == "PUT" })
    }
}

// Network failure: plain connection message.
runAsync {
    let client = TapGitHubClient(transport: { _ in
        throw URLError(.notConnectedToInternet)
    })
    do {
        _ = try await client.login(token: token)
        check("network failure throws", false)
    } catch {
        check("network failure message is plain",
              "\(error)".contains("Could not reach GitHub"))
    }
}

// Existing repo without source.json: created, verified, success.
runAsync {
    let fake = FakeGitHub()
    fake.script = [
        "GET /user": (200, "{\"login\":\"octocat\"}"),
        "GET /repos/octocat/empty-ish": (200,
            "{\"full_name\":\"octocat/empty-ish\",\"default_branch\":\"main\"}"),
        "PUT /contents/source.json": (201, "{\"content\":{\"sha\":\"newsha\"}}"),
    ]
    fake.queues["GET /contents/source.json"] = [
        (404, "{\"message\":\"Not Found\"}"),
        (200, "{\"sha\":\"newsha\"}"),
    ]
    do {
        let result = try await makeClient(fake).publish(
            project: fixtureProject(), owner: "octocat", repo: "empty-ish",
            iconFiles: [], token: token)
        checkEqual("existing repo, no source.json: raw URL", result.url,
                   "https://raw.githubusercontent.com/octocat/empty-ish/main/source.json")
        let put = fake.requests.first {
            $0.method == "PUT" && $0.url.contains("source.json")
        }
        check("existing repo, no source.json: create has no SHA",
              put?.body?["sha"] == nil)
    } catch {
        check("existing repo without source.json succeeds (\(error))", false)
    }
}

// The Devon bug: fresh repo, contents PUT 404s while GitHub
// settles, then succeeds on retry — source.json lands.
runAsync {
    let fake = FakeGitHub()
    fake.script = [
        "GET /user": (200, "{\"login\":\"octocat\"}"),
        "GET /repos/octocat/just-made": (404, "{\"message\":\"Not Found\"}"),
        "POST /user/repos": (201,
            "{\"full_name\":\"octocat/just-made\",\"default_branch\":\"main\"}"),
    ]
    fake.queues["GET /contents/source.json"] = [
        (404, "{\"message\":\"Not Found\"}"),
        (404, "{\"message\":\"Not Found\"}"),
        (200, "{\"sha\":\"newsha\"}"),
    ]
    fake.queues["PUT /contents/source.json"] = [
        (404, "{\"message\":\"Not Found\"}"),
        (201, "{\"content\":{\"sha\":\"newsha\"}}"),
    ]
    let box = DelayBox()
    do {
        let result = try await makeClient(fake, box).publish(
            project: fixtureProject(), owner: "octocat", repo: "just-made",
            iconFiles: [], token: token)
        checkEqual("fresh-repo 404 then success: raw URL", result.url,
                   "https://raw.githubusercontent.com/octocat/just-made/main/source.json")
        checkEqual("fresh-repo 404 retried once",
                   fake.count("PUT", containing: "source.json"), 2)
        checkEqual("retry waited with backoff", box.delays, [0.5])
    } catch {
        check("fresh-repo 404-then-success succeeds (\(error))", false)
    }
}

// Empty-repo 409 on the SHA check is a create, not a failure.
runAsync {
    let fake = FakeGitHub()
    fake.script = [
        "GET /user": (200, "{\"login\":\"octocat\"}"),
        "GET /repos/octocat/bare": (200,
            "{\"full_name\":\"octocat/bare\",\"default_branch\":\"main\"}"),
        "PUT /contents/source.json": (201, "{\"content\":{\"sha\":\"newsha\"}}"),
    ]
    fake.queues["GET /contents/source.json"] = [
        (409, "{\"message\":\"Git Repository is empty.\"}"),
        (200, "{\"sha\":\"newsha\"}"),
    ]
    do {
        let result = try await makeClient(fake).publish(
            project: fixtureProject(), owner: "octocat", repo: "bare",
            iconFiles: [], token: token)
        check("empty-repo 409 still publishes",
              result.url.hasSuffix("/bare/main/source.json"))
    } catch {
        check("empty-repo 409 still publishes (\(error))", false)
    }
}

// Contents PUT 403 (fine-grained token without Contents write):
// plain step + permission error, no retry, no success claim.
runAsync {
    let fake = FakeGitHub()
    fake.script = [
        "GET /user": (200, "{\"login\":\"octocat\"}"),
        "GET /repos/octocat/my-repo": (200,
            "{\"full_name\":\"octocat/my-repo\",\"default_branch\":\"main\"}"),
        "GET /contents/source.json": (404, "{\"message\":\"Not Found\"}"),
        "PUT /contents/source.json": (403,
            "{\"message\":\"Resource not accessible by personal access token\"}"),
    ]
    do {
        _ = try await makeClient(fake).publish(
            project: fixtureProject(), owner: "octocat", repo: "my-repo",
            iconFiles: [], token: token)
        check("contents 403 refused", false)
    } catch {
        check("contents 403 names the step",
              "\(error)".contains("Publishing source.json failed"))
        check("contents 403 names the permission",
              "\(error)".contains("Contents: Read and write"))
        checkEqual("contents 403 not retried",
                   fake.count("PUT", containing: "source.json"), 1)
    }
}

// Verification read-back mismatch: error, never a success.
runAsync {
    let fake = FakeGitHub()
    let other = Data("{\"different\":true}".utf8).base64EncodedString()
    fake.script = [
        "GET /user": (200, "{\"login\":\"octocat\"}"),
        "GET /repos/octocat/my-repo": (200,
            "{\"full_name\":\"octocat/my-repo\",\"default_branch\":\"main\"}"),
        "PUT /contents/source.json": (201, "{\"content\":{\"sha\":\"newsha\"}}"),
        "GET /contents/source.json": (200,
            "{\"sha\":\"othersha\",\"content\":\"\(other)\"}"),
    ]
    fake.queues["GET /contents/source.json"] = [
        (404, "{\"message\":\"Not Found\"}"),
    ]
    do {
        _ = try await makeClient(fake).publish(
            project: fixtureProject(), owner: "octocat", repo: "my-repo",
            iconFiles: [], token: token)
        check("verify mismatch refused", false)
    } catch {
        check("verify mismatch says not verified",
              "\(error)".contains("could not be verified"))
        check("verify mismatch does not claim published",
              "\(error)".contains("not claiming this published"))
    }
}

// Icon upload fails: source.json still lands, failure reported.
runAsync {
    let fake = FakeGitHub()
    fake.script = [
        "GET /user": (200, "{\"login\":\"octocat\"}"),
        "GET /repos/octocat/my-repo": (200,
            "{\"full_name\":\"octocat/my-repo\",\"default_branch\":\"main\"}"),
        "GET /contents/icons/ICON1.png": (404, "{\"message\":\"Not Found\"}"),
        "PUT /contents/icons/ICON1.png": (403,
            "{\"message\":\"Resource not accessible by personal access token\"}"),
        "PUT /contents/source.json": (201, "{\"content\":{\"sha\":\"newsha\"}}"),
    ]
    fake.queues["GET /contents/source.json"] = [
        (404, "{\"message\":\"Not Found\"}"),
        (200, "{\"sha\":\"newsha\"}"),
    ]
    do {
        let result = try await makeClient(fake).publish(
            project: fixtureProject(), owner: "octocat", repo: "my-repo",
            iconFiles: [("ICON1.png", Data([9, 9, 9]))], token: token)
        check("icon failure: source.json still published",
              result.url.hasSuffix("/my-repo/main/source.json"))
        checkEqual("icon failure: one warning", result.warnings.count, 1)
        check("icon failure: warning names the icon",
              result.warnings.first?.contains("ICON1.png") == true)
        checkEqual("icon failure: source.json PUT happened",
                   fake.count("PUT", containing: "source.json"), 1)
    } catch {
        check("icon failure does not block publish (\(error))", false)
    }
}

print("TapGitHubHostTest: \(passed)/\(total) passed, \(failed) failed")
exit(failed == 0 ? 0 : 1)
