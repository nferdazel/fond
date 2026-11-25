/**
 * The app version, read from package.json at build time.
 *
 * Imported rather than hardcoded so the login footer cannot drift from the
 * release again (it said "v6" while the package was 0.4.0). Only the version
 * field is pulled in, so the rest of package.json stays out of the bundle.
 */
import { version } from '../../package.json' with { type: 'json' };

export const APP_VERSION = version;
