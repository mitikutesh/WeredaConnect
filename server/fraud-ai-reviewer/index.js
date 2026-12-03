'use strict';

// FRD-19: Lambda entry point of the AI reviewer (fraud-detection-architecture.md section 21). The advisory cron
// invokes it synchronously; the cron's role is the one granted lambda:InvokeFunction on it, but no resource
// policy restricts other principals of the account that hold a broad invoke permission. The Claude API SDK is
// bundled in the asset (package-lock.json); the AWS SDK for JavaScript v3 that reads the API key ships with the
// Node.js Lambda runtime.

const { Anthropic } = require('@anthropic-ai/sdk');
const { review } = require('./src/review');
const { createKeySource, createInvoker } = require('./src/claude');

const keySource = createKeySource({
  reference: process.env.ANTHROPIC_API_KEY_ARN || '',
  readParameter: async (name) => {
    const { SSMClient, GetParameterCommand } = require('@aws-sdk/client-ssm');
    const out = await new SSMClient({}).send(new GetParameterCommand({ Name: name, WithDecryption: true }));
    return out.Parameter ? out.Parameter.Value : undefined;
  },
  readSecret: async (arn) => {
    const { SecretsManagerClient, GetSecretValueCommand } = require('@aws-sdk/client-secrets-manager');
    const out = await new SecretsManagerClient({}).send(new GetSecretValueCommand({ SecretId: arn }));
    return out.SecretString;
  },
});

const invoke = createInvoker({ keySource, Anthropic });

exports.handler = async (event) => review(event, {
  env: process.env,
  invoke,
  log: (line) => console.log(line),
});
