module.exports = {
  preset: 'ts-jest',
  testEnvironment: 'node',
  roots: ['<rootDir>/test'],
  testMatch: ['**/*.test.ts'],
  // WC-281: the tests from main run against dev with the Lite switches on (see the file).
  setupFiles: ['<rootDir>/test/setup/full-dev-baseline.ts'],
  transform: {
    '^.+\\.tsx?$': 'ts-jest'
  },
  collectCoverageFrom: [
    'lib/**/*.ts',
    '!lib/**/*.d.ts',
    '!lib/**/*.test.ts'
  ],
  coverageDirectory: 'coverage',
  coverageReporters: ['text', 'lcov', 'html'],
  moduleFileExtensions: ['ts', 'tsx', 'js', 'jsx', 'json', 'node'],
  testTimeout: 30000,
  // A test file that synthesizes ApiStacks leaves about 1 GB on the heap of its worker, and the next
  // file adds its own on top: on the GitHub runner (Node's default heap, about 2 GB) the unit job ran
  // out of memory. A worker that ends a file above this limit is replaced before the next file, so
  // every heavy file starts on an empty heap. Setting it also keeps jest from running the files in
  // its own process (which a one-worker run does otherwise), where nothing can be recycled.
  workerIdleMemoryLimit: '256MB'
};
