'use strict';

// FRD-19: the reviewer's one call to the Claude API (api.anthropic.com), with the API key read from SSM
// Parameter Store (dev, staging) or Secrets Manager (prod). The AWS reads are injected, so the tests need no AWS.

const KEY_PREFIX = 'sk-ant-';

/** The key is missing, still the seeded PLACEHOLDER, or not a Claude API key (prod's generated value). */
class ApiKeyUnconfiguredError extends Error {
  constructor(message) {
    super(message);
    this.name = 'ApiKeyUnconfiguredError';
    this.code = 'api_key_unconfigured';
  }
}

/**
 * The API key behind `reference` (ANTHROPIC_API_KEY_ARN), routed on its shape like the server's
 * AwsParameterResolver.GetSecretOrParameterValue: a Secrets Manager ARN reads the secret, any other ARN is an
 * error, anything else is an SSM parameter name read with decryption. Only a valid key is cached (one read per
 * container); a failed read or a placeholder is read again on the next call, so a key put by the owner is picked
 * up without a cold start. Error messages name the reference, never a value.
 */
function createKeySource({ reference, readParameter, readSecret }) {
  let cached = null;

  async function readRaw() {
    if (!reference) throw new ApiKeyUnconfiguredError('api_key_unconfigured: ANTHROPIC_API_KEY_ARN is not set');
    if (reference.includes(':secretsmanager:')) return readSecret(reference);
    if (reference.startsWith('arn:')) {
      throw new Error('ANTHROPIC_API_KEY_ARN must name an SSM parameter or a Secrets Manager secret');
    }
    return readParameter(reference);
  }

  return {
    async get() {
      if (cached !== null) return cached;
      const value = await readRaw();
      const key = typeof value === 'string' ? value.trim() : '';
      if (!key.startsWith(KEY_PREFIX)) {
        throw new ApiKeyUnconfiguredError(
          `api_key_unconfigured: ${reference} holds no Claude API key (a placeholder or an empty value)`,
        );
      }
      cached = key;
      return key;
    },
    reset() {
      cached = null;
    },
  };
}

/**
 * deps.invoke for review(): one Messages API request, no SDK retry (a retry could bill twice; the cron's next
 * hourly run is the retry), and a timeout under the Lambda's 30 seconds. A 401 drops the cached key and client,
 * so a rotated key works on the next call. Every API error is rethrown: the Lambda reports a function error and
 * the fraud-advisory-errors alarm counts it.
 */
function createInvoker({ keySource, Anthropic, timeoutMs = 25_000 }) {
  let client = null;

  return async function invokeClaude(modelId, body) {
    if (client === null) {
      client = new Anthropic({ apiKey: await keySource.get(), maxRetries: 0, timeout: timeoutMs });
    }
    try {
      return await client.messages.create({ ...body, model: modelId });
    } catch (err) {
      if (err instanceof Anthropic.AuthenticationError) {
        client = null;
        keySource.reset();
      }
      throw err;
    }
  };
}

module.exports = { createKeySource, createInvoker, ApiKeyUnconfiguredError };
