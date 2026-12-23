/// Build-time profile for the self-managed Windows fork.
///
/// The release script enables this together with frozen upstream updates. Keeping
/// it compile-time lets ordinary upstream defaults and their tests stay unchanged.
const forkProfileEnabled = bool.fromEnvironment('DSH_FORK_PROFILE');

/// Product name used by the fork's visible identity.
const forkProductName = 'DSH Go Fish';

/// Per-user state root, below the real home directory.
const forkStorageDirectoryName = '.dsh-go-fish';

/// The upstream app's state root; never selected by a fork release.
const upstreamStorageDirectoryName = '.dsh-go';
