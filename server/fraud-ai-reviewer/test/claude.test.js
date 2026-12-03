'use strict';

// FRD-19: the API key source and the Claude API invoker, with fake AWS reads and a fake SDK client (no network,
// no AWS call). Run: npm test (node --test).

const test = require('node:test');
const assert = require('node:assert/strict');
const { createKeySource, createInvoker, ApiKeyUnconfiguredError } = require('../src/claude');

const KEY = 'sk-ant-api03-test-key';
const PARAM = '/wereda-connect-dev/anthropic/api-key';
const SECRET_ARN = 'arn:aws:secretsmanager:me-south-1:123456789012:secret:/wereda-connect-prod/anthropic/api-key-AbCdEf';

function reads(values) {
  const calls = { parameter: [], secret: [] };
  const next = () => {
    const value = values.shift();
    if (value instanceof Error) throw value;
    return value;
  };
  return {
    calls,
    readParameter: async (name) => { calls.parameter.push(name); return next(); },
    readSecret: async (arn) => { calls.secret.push(arn); return next(); },
  };
}

// ── the key source ────────────────────────────────────────

test('a parameter name is read from SSM, a Secrets Manager ARN from Secrets Manager', async () => {
  const ssm = reads([KEY]);
  assert.equal(await createKeySource({ reference: PARAM, ...ssm }).get(), KEY);
  assert.deepEqual(ssm.calls, { parameter: [PARAM], secret: [] });

  const sm = reads([KEY]);
  assert.equal(await createKeySource({ reference: SECRET_ARN, ...sm }).get(), KEY);
  assert.deepEqual(sm.calls, { parameter: [], secret: [SECRET_ARN] });
});

test('any other ARN is refused without a read', async () => {
  const fake = reads([KEY]);
  const source = createKeySource({ reference: 'arn:aws:ssm:eu-north-1:123456789012:parameter/x', ...fake });
  await assert.rejects(() => source.get(), /must name an SSM parameter or a Secrets Manager secret/);
  assert.deepEqual(fake.calls, { parameter: [], secret: [] });
});

test('no reference, a placeholder, an empty value or a generated secret is not a key', async () => {
  await assert.rejects(() => createKeySource({ reference: '', ...reads([]) }).get(), ApiKeyUnconfiguredError);
  for (const value of ['PLACEHOLDER', '', '   ', undefined, 'q8Xb2kLm9PzR4tVw7yNc3HdJ6sFgA1eK']) {
    const source = createKeySource({ reference: PARAM, ...reads([value]) });
    await assert.rejects(() => source.get(), (err) => {
      assert.ok(err instanceof ApiKeyUnconfiguredError);
      assert.equal(err.code, 'api_key_unconfigured');
      assert.ok(err.message.includes(PARAM));
      return true;
    });
  }
});

test('the error never carries the value it read', async () => {
  const source = createKeySource({ reference: PARAM, ...reads(['not-a-key-but-secret-text']) });
  await assert.rejects(() => source.get(), (err) => !err.message.includes('secret-text'));
});

test('a valid key is read once per container; a failed read or a placeholder is read again', async () => {
  const fake = reads([new Error('ThrottlingException'), 'PLACEHOLDER', `  ${KEY}\n`]);
  const source = createKeySource({ reference: PARAM, ...fake });

  await assert.rejects(() => source.get(), /ThrottlingException/);
  await assert.rejects(() => source.get(), ApiKeyUnconfiguredError);
  assert.equal(await source.get(), KEY);
  assert.equal(await source.get(), KEY);
  assert.equal(fake.calls.parameter.length, 3);

  source.reset();
  await assert.rejects(() => source.get());
  assert.equal(fake.calls.parameter.length, 4);
});

// ── the invoker ───────────────────────────────────────────

function fakeSdk(answers) {
  class AuthenticationError extends Error {}
  const made = [];
  class FakeAnthropic {
    constructor(options) {
      this.options = options;
      this.requests = [];
      made.push(this);
      this.messages = {
        create: async (params) => {
          this.requests.push(params);
          const answer = answers.shift();
          if (answer instanceof Error) throw answer;
          return answer;
        },
      };
    }
  }
  FakeAnthropic.AuthenticationError = AuthenticationError;
  return { Anthropic: FakeAnthropic, AuthenticationError, made };
}

function keySourceOf(keys) {
  const state = { gets: 0, resets: 0 };
  return {
    state,
    get: async () => { state.gets += 1; return keys[Math.min(state.gets, keys.length) - 1]; },
    reset: () => { state.resets += 1; },
  };
}

test('one request with the model, the key, no SDK retry and a timeout under the Lambda timeout', async () => {
  const sdk = fakeSdk([{ content: [], stop_reason: 'end_turn' }]);
  const keySource = keySourceOf([KEY]);
  const invoke = createInvoker({ keySource, Anthropic: sdk.Anthropic });

  const answer = await invoke('claude-haiku-5-5', { max_tokens: 4096, messages: [] });

  assert.deepEqual(answer, { content: [], stop_reason: 'end_turn' });
  assert.equal(sdk.made.length, 1);
  assert.deepEqual(sdk.made[0].options, { apiKey: KEY, maxRetries: 0, timeout: 25_000 });
  assert.deepEqual(sdk.made[0].requests, [{ max_tokens: 4096, messages: [], model: 'claude-haiku-5-5' }]);
});

test('the client is built once and reused', async () => {
  const sdk = fakeSdk([{}, {}]);
  const keySource = keySourceOf([KEY]);
  const invoke = createInvoker({ keySource, Anthropic: sdk.Anthropic });

  await invoke('claude-haiku-5-5', {});
  await invoke('claude-haiku-5-5', {});

  assert.equal(sdk.made.length, 1);
  assert.equal(keySource.state.gets, 1);
});

test('a 401 drops the key and the client, then is rethrown; the next call reads the key again', async () => {
  const answers = [];
  const sdk = fakeSdk(answers);
  answers.push(new sdk.AuthenticationError('401 authentication_error'), { ok: true });
  const keySource = keySourceOf(['sk-ant-old', 'sk-ant-new']);
  const invoke = createInvoker({ keySource, Anthropic: sdk.Anthropic });

  await assert.rejects(() => invoke('claude-haiku-5-5', {}), /authentication_error/);
  assert.equal(keySource.state.resets, 1);

  assert.deepEqual(await invoke('claude-haiku-5-5', {}), { ok: true });
  assert.equal(keySource.state.gets, 2);
  assert.equal(sdk.made.length, 2);
  assert.equal(sdk.made[1].options.apiKey, 'sk-ant-new');
});

test('any other API error is rethrown and keeps the key', async () => {
  const sdk = fakeSdk([Object.assign(new Error('529 overloaded_error'), { status: 529 }), {}]);
  const keySource = keySourceOf([KEY]);
  const invoke = createInvoker({ keySource, Anthropic: sdk.Anthropic });

  await assert.rejects(() => invoke('claude-haiku-5-5', {}), /overloaded_error/);
  await invoke('claude-haiku-5-5', {});

  assert.equal(keySource.state.resets, 0);
  assert.equal(sdk.made.length, 1);
});

test('a missing key stops before any request', async () => {
  const sdk = fakeSdk([{}]);
  const keySource = {
    get: async () => { throw new ApiKeyUnconfiguredError('api_key_unconfigured: x'); },
    reset: () => {},
  };
  const invoke = createInvoker({ keySource, Anthropic: sdk.Anthropic });

  await assert.rejects(() => invoke('claude-haiku-5-5', {}), ApiKeyUnconfiguredError);
  assert.equal(sdk.made.length, 0);
});
