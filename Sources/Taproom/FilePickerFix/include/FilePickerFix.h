#ifndef TAP_FILE_PICKER_FIX_H
#define TAP_FILE_PICKER_FIX_H

/// Installs Taproom's own file-picker fix. Call once, early, on the
/// main thread (TaproomApp.init, v1.0.1). Idempotent.
/// Ported from BrewStore v1.0.7 (same code ESign Clean ships);
/// see VENDORED-FROM.txt.
///
/// Two halves (see VENDORED-FROM.txt in this directory and the v1.0.7
/// notes in BUILD-NOTES.md):
///
///  - BRWInstallFilePickerFix() (FilePickerFix.m): Feather/RyukSign's
///    fix, vendored verbatim (GPL-3.0): forces
///    UIDocumentPickerViewController into copy mode and relocates
///    picked files that land outside the sandbox into tmp before the
///    app sees them.
///  - BRWInstallHostIdentityFix() (HostIdentityFix.m): BrewStore's own
///    code, ported unchanged. When the signed application-identifier differs from the
///    bundle ID (re-signed with an explicit provisioning profile while
///    keeping the bundle ID), UIKit fills the document picker's host
///    identity from the bundle ID and the picker service rejects it
///    (picker opens empty / returns nothing). This rewrites the host
///    identifier to the signed app ID. Self-gating: does nothing when
///    the IDs match, the entitlement is missing, or it is a wildcard.
///    The DocumentManager classes may not be loaded at launch, so the
///    host-identity half is also (re-)installed from the picker
///    initialisers — it is idempotent, so calling it again is free.
void TapFilePickerFixInstall(void);

/// Feather's picker fix (FilePickerFix.m). Idempotent.
void BRWInstallFilePickerFix(void);

/// Host-identity fix (HostIdentityFix.m). Idempotent; safe to call
/// repeatedly (a later call is a no-op once installed, and a no-op
/// until the DocumentManager classes are loaded).
void BRWInstallHostIdentityFix(void);

#endif
