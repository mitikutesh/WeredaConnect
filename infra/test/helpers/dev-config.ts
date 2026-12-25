import { environments, EnvironmentConfig } from '../../lib/config/environments';

/**
 * WC-281: the two dev configurations the tests use on the release/lite branch.
 *
 * `deployedDevConfig` is dev exactly as environments.ts declares it, which on this branch is the
 * Lite release (paymentsEnabled and faydaEnabled false). The Lite tests (lite-mode.test.ts and the
 * Lite case of cdk-synth.test.ts) build their stacks from it.
 *
 * `fullDevConfig` is the same entry with the two Lite switches back on: dev as it is on main.
 * test/setup/full-dev-baseline.ts puts it in `environments['dev']` before every test file, so the
 * tests that come from main keep testing the full stack through `environments['dev']` without an
 * edit, and a merge from main brings its new tests in without a conflict.
 */
export const deployedDevConfig: EnvironmentConfig = environments['dev'];

export const fullDevConfig: EnvironmentConfig = {
  ...deployedDevConfig,
  paymentsEnabled: true,
  faydaEnabled: true,
};
