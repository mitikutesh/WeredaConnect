import { environments } from '../../lib/config/environments';
import { fullDevConfig } from '../helpers/dev-config';

// WC-281: runs before each test file (jest.config.js, setupFiles). On the release/lite branch the dev
// entry of environments.ts is the Lite release, but nearly every test that comes from main builds
// its stacks from `environments['dev']` and expects the escrow and Fayda pieces. Those tests get
// dev as it is on main; the Lite stack has its own tests, which read the real entry from
// test/helpers/dev-config.ts (`deployedDevConfig`) and check that it is the Lite one.
environments['dev'] = fullDevConfig;
