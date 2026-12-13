// TapGitHub.swift
//
// Taproom v1.0.0 — publish a source to a GitHub repo the author
// owns: create-or-update the repo, commit icons + source.json,
// hand back the raw.githubusercontent source URL.
//
// v1.0.4 — Devon, on device: publish "only creates the repo",
// source.json never landed. The flow uploaded icons first with
// no retry, so one contents call racing repo creation (GitHub
// answers 404/409 briefly while a fresh repo + its auto-init
// commit settle) aborted the whole publish before source.json
// was attempted, and nothing verified the result. Now: contents
// writes retry transient 404/409/422 with bounded backoff, an
// icon failure is reported but never blocks source.json, every
// error names its step, and publish only claims success after
// reading source.json back from GitHub and matching it.
// Foundation only, host-testable: request construction and
// response parsing are pure, and the client's transport is
// injectable so host tests run the whole publish flow against
// fixtures — no real GitHub calls in tests, ever.
//
// The token is the author's own personal access token (repo
// scope). It lives in the Keychain (TapKeychain), is sent only
// to api.github.com in the Authorization header, and is never
// logged or written into the repo.

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum TapGitHub {

    static let apiBase = "https://api.github.com"

    // MARK: - Request builders (pure)

    private static func request(method: String, path: String, token: String,
                                body: [String: Any]? = nil) -> URLRequest {
        var req = URLRequest(url: URL(string: apiBase + path)!)
        req.httpMethod = method
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        req.setValue("TapRoom/\(Taproom.version)", forHTTPHeaderField: "User-Agent")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        return req
    }

    static func userRequest(token: String) -> URLRequest {
        request(method: "GET", path: "/user", token: token)
    }

    static func repoRequest(owner: String, repo: String, token: String) -> URLRequest {
        request(method: "GET",
                path: "/repos/\(escape(owner))/\(escape(repo))",
                token: token)
    }

    static func createRepoRequest(name: String, description: String,
                                  token: String) -> URLRequest {
        request(method: "POST", path: "/user/repos", token: token, body: [
            "name": name,
            "description": description,
            "private": false,
            "auto_init": true,
        ])
    }

    /// Escape each path component, keeping the slashes.
    static func escapePath(_ path: String) -> String {
        path.split(separator: "/", omittingEmptySubsequences: false)
            .map { escape(String($0)) }
            .joined(separator: "/")
    }

    static func contentsRequest(owner: String, repo: String, path: String,
                                token: String) -> URLRequest {
        request(method: "GET",
                path: "/repos/\(escape(owner))/\(escape(repo))/contents/\(escapePath(path))",
                token: token)
    }

    /// Create-or-update one file. `sha` is the current blob SHA
    /// when updating, nil when creating.
    static func putContentsRequest(owner: String, repo: String, path: String,
                                   data: Data, message: String, sha: String?,
                                   token: String) -> URLRequest {
        var body: [String: Any] = [
            "message": message,
            "content": data.base64EncodedString(),
        ]
        if let sha { body["sha"] = sha }
        return request(method: "PUT",
                       path: "/repos/\(escape(owner))/\(escape(repo))/contents/\(escapePath(path))",
                       token: token, body: body)
    }

    static func escape(_ component: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return component.addingPercentEncoding(withAllowedCharacters: allowed)
            ?? component
    }

    /// The public source URL once published.
    static func rawURL(owner: String, repo: String, branch: String,
                       path: String) -> String {
        "https://raw.githubusercontent.com/\(owner)/\(repo)/\(branch)/\(path)"
    }

    // MARK: - Response parsers (pure)

    static func parseLogin(data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data),
              let dict = json as? [String: Any] else { return nil }
        return dict["login"] as? String
    }

    struct RepoInfo: Equatable {
        var fullName: String
        var defaultBranch: String
        var htmlURL: String
    }

    static func parseRepo(data: Data) -> RepoInfo? {
        guard let json = try? JSONSerialization.jsonObject(with: data),
              let dict = json as? [String: Any],
              let fullName = dict["full_name"] as? String else { return nil }
        return RepoInfo(
            fullName: fullName,
            defaultBranch: (dict["default_branch"] as? String) ?? "main",
            htmlURL: (dict["html_url"] as? String) ?? "")
    }

    /// Current blob SHA of a contents GET, nil when absent.
    static func parseContentsSHA(data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data),
              let dict = json as? [String: Any] else { return nil }
        return dict["sha"] as? String
    }

    /// download_url from a contents PUT response.
    static func parsePutDownloadURL(data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data),
              let dict = json as? [String: Any],
              let content = dict["content"] as? [String: Any] else { return nil }
        return content["download_url"] as? String
    }

    /// Blob SHA from a contents PUT response (content.sha).
    static func parsePutSHA(data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data),
              let dict = json as? [String: Any],
              let content = dict["content"] as? [String: Any] else { return nil }
        return content["sha"] as? String
    }

    /// Decoded file bytes from a contents GET (base64, wrapped
    /// with newlines by GitHub). Nil when absent/undecodable.
    static func parseContentsContent(data: Data) -> Data? {
        guard let json = try? JSONSerialization.jsonObject(with: data),
              let dict = json as? [String: Any],
              let encoded = dict["content"] as? String else { return nil }
        let compact = encoded.filter { !$0.isWhitespace }
        return Data(base64Encoded: compact)
    }

    /// Plain-language message for a failed GitHub call.
    static func errorMessage(status: Int, data: Data) -> String {
        let apiMessage = (try? JSONSerialization.jsonObject(with: data))
            .flatMap { $0 as? [String: Any] }
            .flatMap { $0["message"] as? String }
        switch status {
        case 401:
            return "GitHub rejected the token. Check it in Settings — it needs the “repo” scope and must not be expired."
        case 403:
            if let apiMessage, apiMessage.lowercased().contains("rate limit") {
                return "GitHub rate-limited the request. Wait a few minutes and try again."
            }
            return "GitHub refused the request (403)\(apiMessage.map { ": \($0)" } ?? ""). The token may lack permission to write to this repo — a classic token needs the “repo” scope; a fine-grained token needs Contents: Read and write (and Administration: Read and write to create the repo) for this repo."
        case 404:
            return "GitHub could not find that (404)\(apiMessage.map { ": \($0)" } ?? ""). The repo or file may not exist, or the token cannot see it — check the owner and repo name."
        case 409:
            return "GitHub reported a conflict — the file changed while publishing. Try publishing again."
        case 422:
            return "GitHub would not accept that\(apiMessage.map { ": \($0)" } ?? ""). The repo name may already be taken, or contain characters GitHub does not allow."
        default:
            return "GitHub returned an error (\(status))\(apiMessage.map { ": \($0)" } ?? "")."
        }
    }
}

// MARK: - Client

/// Publishes one project. Transport and sleep are injectable for
/// host tests; the defaults are URLSession against api.github.com
/// and a real delay.
struct TapGitHubClient {
    typealias Transport = (URLRequest) async throws -> (Data, Int)

    var transport: Transport
    /// Seconds to wait between transient-failure retries.
    var sleep: (Double) async -> Void

    /// Bounded backoff for contents writes. GitHub can answer
    /// 404/409 for a short while after a repo is created (the
    /// repo and its auto-init commit are still settling), and
    /// 422 when a file appeared between the SHA check and the
    /// write — all three clear on a fresh attempt.
    static let retryDelays: [Double] = [0.5, 1, 2, 4]

    init(transport: Transport? = nil,
         sleep: ((Double) async -> Void)? = nil) {
        self.transport = transport ?? { request in
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            return (data, status)
        }
        self.sleep = sleep ?? { seconds in
            try? await Task.sleep(
                nanoseconds: UInt64(seconds * 1_000_000_000))
        }
    }

    enum PublishError: LocalizedError {
        case message(String)
        var errorDescription: String? {
            switch self { case .message(let text): return text }
        }
    }

    struct PublishResult: Equatable {
        /// Raw source URL — only handed back after source.json
        /// was read back from GitHub and matched what was sent.
        var url: String
        /// Non-fatal problems (e.g. an icon that would not
        /// upload), stated plainly. Empty means clean.
        var warnings: [String]
    }

    /// Who the token belongs to. Throws a plain message on failure.
    func login(token: String) async throws -> String {
        let (data, status) = try await send(TapGitHub.userRequest(token: token))
        guard status == 200, let login = TapGitHub.parseLogin(data: data) else {
            throw PublishError.message(
                "Checking your GitHub token failed: "
                + TapGitHub.errorMessage(status: status, data: data))
        }
        return login
    }

    /// Publish `project` to owner/repo, uploading `iconFiles`
    /// (file name → PNG bytes) under icons/ so the live
    /// source.json points at hosted icons. An icon that fails
    /// is reported in the result's warnings and never blocks
    /// source.json. Success is only claimed after source.json
    /// is read back from GitHub and matches. `progress` reports
    /// plain steps for the UI.
    func publish(project: TapProject, owner: String, repo: String,
                 iconFiles: [(name: String, data: Data)], token: String,
                 progress: @escaping (String) -> Void = { _ in })
        async throws -> PublishResult {
        let owner = owner.trimmingCharacters(in: .whitespaces)
        let repo = repo.trimmingCharacters(in: .whitespaces)
        guard !owner.isEmpty, !repo.isEmpty else {
            throw PublishError.message("Enter the GitHub owner and repo name to publish to.")
        }
        progress("Checking your GitHub token…")
        let login = try await login(token: token)
        progress("Checking \(owner)/\(repo)…")
        let repoInfo = try await ensureRepo(owner: owner, repo: repo,
                                            login: login, project: project,
                                            token: token, progress: progress)
        let branch = repoInfo.defaultBranch
        // Hosted icon URLs are deterministic, so the JSON can be
        // generated before the uploads.
        var rewrites: [String: String] = [:]
        for icon in iconFiles {
            rewrites[icon.name] = TapGitHub.rawURL(
                owner: owner, repo: repo, branch: branch,
                path: "icons/\(icon.name)")
        }
        var warnings: [String] = []
        for icon in iconFiles {
            progress("Uploading icon \(icon.name)…")
            do {
                _ = try await putFile(
                    owner: owner, repo: repo,
                    path: "icons/\(icon.name)", data: icon.data,
                    message: "TapRoom: update icon \(icon.name)",
                    step: "Uploading icon \(icon.name)",
                    token: token)
            } catch {
                // Never let an icon block source.json.
                warnings.append(
                    "Icon \(icon.name) could not be uploaded, so the "
                    + "published source points at an icon that is not "
                    + "there yet. \(error.localizedDescription)")
            }
        }
        progress("Publishing source.json…")
        let json = TapSourceJSON.generate(project: project,
                                          iconURLRewrites: rewrites)
        let putSHA = try await putFile(
            owner: owner, repo: repo, path: "source.json",
            data: json,
            message: "TapRoom: publish \(project.title) source",
            step: "Publishing source.json",
            token: token)
        progress("Checking source.json on GitHub…")
        try await verifySourceJSON(owner: owner, repo: repo,
                                   expected: json, putSHA: putSHA,
                                   token: token)
        return PublishResult(
            url: TapGitHub.rawURL(owner: owner, repo: repo,
                                  branch: branch, path: "source.json"),
            warnings: warnings)
    }

    private func ensureRepo(owner: String, repo: String, login: String,
                            project: TapProject, token: String,
                            progress: (String) -> Void) async throws -> TapGitHub.RepoInfo {
        let (data, status) = try await send(
            TapGitHub.repoRequest(owner: owner, repo: repo, token: token))
        if status == 200, let info = TapGitHub.parseRepo(data: data) {
            return info
        }
        guard status == 404 else {
            throw PublishError.message(
                "Checking \(owner)/\(repo) failed: "
                + TapGitHub.errorMessage(status: status, data: data))
        }
        guard owner.lowercased() == login.lowercased() else {
            throw PublishError.message(
                "\(owner)/\(repo) does not exist, and TapRoom can only create repos under your own account (\(login)). Create the repo on GitHub first, or publish to \(login)/\(repo).")
        }
        progress("Creating \(owner)/\(repo)…")
        let description = "A BrewStore source, published with TapRoom."
        let (createData, createStatus) = try await send(
            TapGitHub.createRepoRequest(name: repo, description: description,
                                        token: token))
        guard createStatus == 201, let info = TapGitHub.parseRepo(data: createData) else {
            throw PublishError.message(
                "Creating \(owner)/\(repo) failed: "
                + TapGitHub.errorMessage(status: createStatus, data: createData))
        }
        return info
    }

    /// Create-or-update one file, retrying the transient
    /// answers (404/409 while a fresh repo settles, 422 when
    /// the SHA went stale) with bounded backoff. Each attempt
    /// re-checks the current SHA. Returns the new blob SHA from
    /// the PUT response when GitHub sends one. Any final
    /// failure names the step and GitHub's reason.
    private func putFile(owner: String, repo: String, path: String,
                         data: Data, message: String, step: String,
                         token: String) async throws -> String? {
        var lastFailure = ""
        for attempt in 0...Self.retryDelays.count {
            if attempt > 0 {
                await sleep(Self.retryDelays[attempt - 1])
            }
            let (getData, getStatus) = try await send(
                TapGitHub.contentsRequest(owner: owner, repo: repo,
                                          path: path, token: token))
            var sha: String?
            if getStatus == 200 {
                sha = TapGitHub.parseContentsSHA(data: getData)
            } else if getStatus == 404 || getStatus == 409 {
                // 404: file (or a just-created repo) not there
                // yet. 409: repo still empty. Either way this
                // is a create; the PUT below may still need a
                // retry while GitHub settles.
                sha = nil
            } else {
                throw PublishError.message(
                    "\(step) failed: "
                    + TapGitHub.errorMessage(status: getStatus, data: getData))
            }
            let (putData, putStatus) = try await send(
                TapGitHub.putContentsRequest(owner: owner, repo: repo,
                                             path: path, data: data,
                                             message: message, sha: sha,
                                             token: token))
            if putStatus == 200 || putStatus == 201 {
                return TapGitHub.parsePutSHA(data: putData)
            }
            lastFailure = TapGitHub.errorMessage(status: putStatus,
                                                 data: putData)
            // 404/409: fresh repo still settling. 422: SHA went
            // stale between check and write. Retry those; a
            // permission/auth failure will not fix itself.
            guard putStatus == 404 || putStatus == 409
                    || putStatus == 422 else {
                throw PublishError.message("\(step) failed: \(lastFailure)")
            }
        }
        throw PublishError.message(
            "\(step) failed after \(Self.retryDelays.count + 1) tries: "
            + lastFailure)
    }

    /// Read source.json back and require it to match what was
    /// sent (exact bytes, or the blob SHA GitHub returned for
    /// the write). Retries briefly for GitHub's propagation;
    /// a mismatch is an error, never a success.
    private func verifySourceJSON(owner: String, repo: String,
                                  expected: Data, putSHA: String?,
                                  token: String) async throws {
        var lastSeen = "GitHub did not return source.json."
        for attempt in 0...Self.retryDelays.count {
            if attempt > 0 {
                await sleep(Self.retryDelays[attempt - 1])
            }
            let (data, status) = try await send(
                TapGitHub.contentsRequest(owner: owner, repo: repo,
                                          path: "source.json",
                                          token: token))
            if status == 200 {
                if let content = TapGitHub.parseContentsContent(data: data),
                   content == expected {
                    return
                }
                if let putSHA,
                   TapGitHub.parseContentsSHA(data: data) == putSHA {
                    return
                }
                lastSeen = "the source.json on GitHub does not match "
                    + "what TapRoom sent."
            } else {
                lastSeen = TapGitHub.errorMessage(status: status, data: data)
            }
        }
        throw PublishError.message(
            "Publishing source.json could not be verified: \(lastSeen) "
            + "TapRoom is not claiming this published — check "
            + "\(owner)/\(repo) on GitHub, then try publishing again.")
    }

    private func send(_ request: URLRequest) async throws -> (Data, Int) {
        do {
            return try await transport(request)
        } catch let error as PublishError {
            throw error
        } catch {
            throw PublishError.message(
                "Could not reach GitHub. Check your connection and try again. (\(error.localizedDescription))")
        }
    }
}
