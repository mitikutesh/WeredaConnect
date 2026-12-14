import * as cdk from 'aws-cdk-lib';
import { Template, Match } from 'aws-cdk-lib/assertions';
import { DatabaseStack } from '../../lib/stacks/database-stack';
import { ApiStack } from '../../lib/stacks/api-stack';
import { MonitoringStack } from '../../lib/stacks/monitoring-stack';
import { environments, EnvironmentConfig } from '../../lib/config/environments';

// FRD-19: the AI advisory reviewer (fraud spec section 21, specs/decisions/frd-19-ai-advisory-reviewer.md). Kept out
// of stack.test.ts on purpose (sibling branches edit that file).

const devConfig = environments['dev'];
const REVIEWER = 'wereda-connect-dev-fraud-ai-reviewer';
const CRON = 'wereda-connect-dev-fraud-advisory';

type Statement = { Action: string | string[]; Resource: unknown; Effect?: string; Condition?: unknown };

function apiTemplate(envConfig: EnvironmentConfig = devConfig): Template {
  const app = new cdk.App();
  const db = new DatabaseStack(app, 'DbStack', {
    env: { account: '123456789012', region: envConfig.region },
    envConfig,
  });
  const api = new ApiStack(app, 'TestApiStack', {
    env: { account: '123456789012', region: envConfig.region },
    envConfig,
    usersTable: db.usersTable,
    cropsTable: db.cropsTable,
    tripsTable: db.tripsTable,
    rateLimitsTable: db.rateLimitsTable,
    syncMetadataTable: db.syncMetadataTable,
    deliveriesTable: db.deliveriesTable,
    paymentsTable: db.paymentsTable,
    escrowsTable: db.escrowsTable,
    escrowAuditTable: db.escrowAuditTable,
    escrowLedgerTable: db.escrowLedgerTable,
    escrowIdempotencyTable: db.escrowIdempotencyTable,
    deliveryQrSecretsTable: db.deliveryQrSecretsTable,
    ordersTable: db.ordersTable,
    fraudSignalsTable: db.fraudSignalsTable,
    intentsTable: db.intentsTable,
    deviceTokensTable: db.deviceTokensTable,
    matchEventsTable: db.matchEventsTable,
    ratingsTable: db.ratingsTable,
    messagesTable: db.messagesTable,
    notificationsTable: db.notificationsTable,
    tripLocationsTable: db.tripLocationsTable,
    listingReportsTable: db.listingReportsTable,
    reputationEventsTable: db.reputationEventsTable,
    transactionAuditTable: db.transactionAuditTable,
    uploadsBucket: db.uploadsBucket,
  });
  return Template.fromStack(api);
}

function functionOf(template: Template, functionName: string): { id: string; props: Record<string, any> } {
  const fns = template.findResources('AWS::Lambda::Function');
  const id = Object.keys(fns).find((key) => fns[key].Properties?.FunctionName === functionName);
  if (!id) {
    throw new Error(`no Lambda named ${functionName}`);
  }
  return { id, props: fns[id].Properties };
}

function statementsOf(template: Template, functionName: string): Statement[] {
  const fn = functionOf(template, functionName).props;
  const roleId = (fn.Role as { 'Fn::GetAtt': [string, string] })['Fn::GetAtt'][0];
  return Object.values(template.findResources('AWS::IAM::Policy'))
    .filter((p) => JSON.stringify(p.Properties.Roles).includes(`"${roleId}"`))
    .flatMap((p) => p.Properties.PolicyDocument.Statement as Statement[]);
}

const actionsOf = (s: Statement): string[] => (Array.isArray(s.Action) ? s.Action : [s.Action]);

/** Whether a statement's resources mention `hint` (a table's logical id, an ARN fragment). */
const mentions = (s: Statement, hint: string) => JSON.stringify(s.Resource).includes(hint);

describe('FRD-19 AI advisory reviewer (ApiStack)', () => {
  const template = apiTemplate();

  test('the reviewer is a Node.js 24 Lambda on ARM64, 30 s, on in dev with Haiku 5.5 on the Claude API', () => {
    const fn = functionOf(template, REVIEWER).props;
    expect(fn.Runtime).toBe('nodejs24.x');
    expect(fn.Architectures).toEqual(['arm64']);
    expect(fn.Handler).toBe('index.handler');
    expect(fn.Timeout).toBe(30);
    expect(fn.MemorySize).toBe(256);
    expect(fn.ReservedConcurrentExecutions).toBeUndefined(); // dev: the account limit is 10
    expect(fn.VpcConfig).toBeUndefined(); // internet egress to api.anthropic.com without a NAT
    // The key's parameter name, never the key itself.
    expect(fn.Environment.Variables).toEqual({
      AI_REVIEW_ENABLED: 'true',
      AI_REVIEW_MODEL_ID: 'claude-haiku-5-5',
      ANTHROPIC_API_KEY_ARN: '/wereda-connect-dev/anthropic/api-key',
    });
  });

  test('the reviewer asks for a month of logs; dev caps it at a week (maxLogRetentionDays)', () => {
    template.hasResourceProperties('AWS::Logs::LogGroup', {
      LogGroupName: `/aws/lambda/${REVIEWER}`,
      RetentionInDays: 7,
    });
  });

  test('the reviewer may only read its API key parameter: no Bedrock, no table, no queue, no other Lambda', () => {
    const statements = statementsOf(template, REVIEWER);
    expect(statements.length).toBeGreaterThan(0);
    for (const s of statements) {
      expect(actionsOf(s).every((a) => a.startsWith('ssm:'))).toBe(true);
      expect(actionsOf(s).some((a) => a.startsWith('ssm:Put') || a.startsWith('ssm:Delete'))).toBe(false);
      expect(mentions(s, 'parameter/wereda-connect-dev/anthropic/api-key')).toBe(true);
    }
    expect(statements.flatMap(actionsOf)).toContain('ssm:GetParameter');
  });

  test('prod keeps the key in a Secrets Manager secret, read by the reviewer only, even with the reviewer off', () => {
    const prodConfig = environments['prod'];
    expect(prodConfig.aiReviewEnabled ?? false).toBe(false);
    const prod = apiTemplate(prodConfig);
    prod.hasResourceProperties('AWS::SecretsManager::Secret', { Name: '/wereda-connect-prod/anthropic/api-key' });
    const secretId = Object.keys(prod.findResources('AWS::SecretsManager::Secret', {
      Properties: { Name: '/wereda-connect-prod/anthropic/api-key' },
    }))[0];

    const fn = functionOf(prod, 'wereda-connect-prod-fraud-ai-reviewer').props;
    expect(fn.Environment.Variables.ANTHROPIC_API_KEY_ARN).toEqual({ Ref: secretId });
    const statements = statementsOf(prod, 'wereda-connect-prod-fraud-ai-reviewer');
    expect(statements.flatMap(actionsOf)).toContain('secretsmanager:GetSecretValue');
    expect(statements.every((s) => mentions(s, secretId))).toBe(true);
    expect(statements.flatMap(actionsOf).some((a) => a.startsWith('bedrock:'))).toBe(false);
  });

  test('the kill switch off keeps the key and its grant (a removed secret is deleted with no recovery window)', () => {
    const off = apiTemplate({ ...devConfig, aiReviewEnabled: false });
    expect(functionOf(off, REVIEWER).props.Environment.Variables.ANTHROPIC_API_KEY_ARN)
      .toBe('/wereda-connect-dev/anthropic/api-key');
    expect(statementsOf(off, REVIEWER).some((s) => mentions(s, 'anthropic/api-key'))).toBe(true);
  });

  test('the cron is the AOT bootstrap with the switch on in dev, the reviewer named, 3 minutes, one at a time', () => {
    const fn = functionOf(template, CRON).props;
    expect(fn.Runtime).toBe('provided.al2023');
    expect(fn.Timeout).toBe(180);
    expect(fn.Environment.Variables).toEqual(expect.objectContaining({
      FUNCTION_HANDLER: 'FraudAdvisoryCronFunction',
      FRAUD_AI_REVIEW_ENABLED: 'true',
      FRAUD_AI_REVIEWER_FUNCTION: expect.anything(),
      FRAUD_SIGNALS_TABLE: expect.anything(),
      USERS_TABLE: expect.anything(),
      TRANSACTION_AUDIT_TABLE: expect.anything(),
    }));
    expect(JSON.stringify(fn.Environment.Variables.FRAUD_AI_REVIEWER_FUNCTION)).toContain('FraudAiReviewerFunction');
  });

  test('the cron reads fraud signals, users rows and the audit, puts fraud-signal rows and invokes the reviewer: nothing else', () => {
    const statements = statementsOf(template, CRON);
    const dynamo = statements.filter((s) => actionsOf(s).some((a) => a.startsWith('dynamodb:')));
    const byResource = dynamo.map((s) => ({ actions: actionsOf(s).sort(), resource: JSON.stringify(s.Resource) }));

    // No grant names a money or order table, and no update or delete exists at all.
    for (const { resource } of byResource) {
      expect(resource).toMatch(/FraudSignals|UsersTable|TransactionAudit/);
      expect(resource).not.toMatch(/Escrow|Orders|Deliveries|Crops|Trips|Payments/);
    }
    const allDynamo = byResource.flatMap((r) => r.actions);
    expect([...new Set(allDynamo)].sort()).toEqual(['dynamodb:GetItem', 'dynamodb:PutItem', 'dynamodb:Query']);

    const putOn = byResource.filter((r) => r.actions.includes('dynamodb:PutItem')).map((r) => r.resource);
    expect(putOn).toHaveLength(1);
    expect(putOn[0]).toContain('FraudSignals');
    expect(putOn[0]).not.toContain('/index/');

    expect(byResource.some((r) => r.resource.includes('/index/StatusCreatedAtIndex') && r.actions.join() === 'dynamodb:Query')).toBe(true);
    expect(byResource.some((r) => r.resource.includes('UsersTable') && r.actions.join() === 'dynamodb:GetItem')).toBe(true);
    expect(byResource.some((r) => r.resource.includes('/index/EntityIndex') && r.actions.join() === 'dynamodb:Query')).toBe(true);

    const invoke = statements.filter((s) => actionsOf(s).some((a) => a.startsWith('lambda:')));
    expect(invoke).toHaveLength(1);
    expect(JSON.stringify(invoke[0].Resource)).toContain('FraudAiReviewerFunction');
    expect(statements.flatMap(actionsOf).some((a) => a.startsWith('bedrock:'))).toBe(false);
  });

  test('an hourly rule runs the cron, enabled in dev', () => {
    template.hasResourceProperties('AWS::Events::Rule', {
      Name: 'wereda-connect-dev-fraud-advisory-hourly',
      ScheduleExpression: 'rate(1 hour)',
      State: 'ENABLED',
      Targets: Match.arrayWith([
        Match.objectLike({
          Arn: { 'Fn::GetAtt': [Match.stringLikeRegexp('^FraudAdvisoryCronFunction'), 'Arn'] },
          Input: JSON.stringify({ body: JSON.stringify({ action: 'ai_review' }) }),
        }),
      ]),
    });
  });

  test('aiReviewEnabled false turns both switches and the rule off', () => {
    const off = apiTemplate({ ...devConfig, aiReviewEnabled: false });
    expect(functionOf(off, REVIEWER).props.Environment.Variables.AI_REVIEW_ENABLED).toBe('false');
    expect(functionOf(off, CRON).props.Environment.Variables.FRAUD_AI_REVIEW_ENABLED).toBe('false');
    off.hasResourceProperties('AWS::Events::Rule', {
      Name: 'wereda-connect-dev-fraud-advisory-hourly',
      State: 'DISABLED',
    });
  });

  // FUP-145
  test('aiReviewMaxPerRun unset leaves FRAUD_AI_REVIEW_MAX_PER_RUN off the cron (the server default of 5 stands)', () => {
    for (const name of ['dev', 'staging', 'prod']) {
      expect([name, environments[name].aiReviewMaxPerRun]).toEqual([name, undefined]);
    }
    expect(functionOf(template, CRON).props.Environment.Variables).not.toHaveProperty('FRAUD_AI_REVIEW_MAX_PER_RUN');
  });

  test('aiReviewMaxPerRun set reaches the cron as FRAUD_AI_REVIEW_MAX_PER_RUN, and never the reviewer', () => {
    const capped = apiTemplate({ ...devConfig, aiReviewMaxPerRun: 12 });
    expect(functionOf(capped, CRON).props.Environment.Variables.FRAUD_AI_REVIEW_MAX_PER_RUN).toBe('12');
    expect(functionOf(capped, REVIEWER).props.Environment.Variables).not.toHaveProperty('FRAUD_AI_REVIEW_MAX_PER_RUN');
  });

  test.each([0, 21, 2.5, -1, Number.NaN])('aiReviewMaxPerRun %p fails the synth (outside 1 to 20)', (value) => {
    expect(() => apiTemplate({ ...devConfig, aiReviewMaxPerRun: value })).toThrow(
      /aiReviewMaxPerRun must be a whole number from 1 to 20/,
    );
  });

  test('the async invoke of the cron is never retried (a retry could call the Claude API again)', () => {
    template.hasResourceProperties('AWS::Lambda::EventInvokeConfig', {
      FunctionName: { Ref: functionOf(template, CRON).id },
      MaximumRetryAttempts: 0,
    });
  });

  test('only dev has the reviewer on (Haiku 5.5); staging and prod ship with it off', () => {
    expect(environments['dev'].aiReviewEnabled).toBe(true);
    expect(environments['dev'].aiReviewModelId).toBe('claude-haiku-5-5');
    for (const name of ['staging', 'prod']) {
      expect([name, environments[name].aiReviewEnabled ?? false]).toEqual([name, false]);
      expect([name, environments[name].aiReviewModelId]).toEqual([name, 'claude-opus-5-5']);
    }
  });

  test('no environment keeps a Bedrock Region setting', () => {
    for (const name of ['dev', 'staging', 'prod']) {
      expect([name, 'aiReviewBedrockRegion' in environments[name]]).toEqual([name, false]);
    }
  });

  test('an unset model id falls back to claude-opus-5-5', () => {
    const { aiReviewModelId: _unused, ...noModel } = devConfig;
    const unset = apiTemplate(noModel as EnvironmentConfig);
    expect(functionOf(unset, REVIEWER).props.Environment.Variables.AI_REVIEW_MODEL_ID).toBe('claude-opus-5-5');
  });

  test.each([
    'eu.anthropic.claude-haiku-5-5',
    'anthropic.claude-haiku-5-5',
    'global.anthropic.claude-opus-5-5',
    'Claude-Haiku-5-5',
    '',
  ])('a model id that is not a Claude API id (%p) fails the synth', (modelId) => {
    expect(() => apiTemplate({ ...devConfig, aiReviewModelId: modelId })).toThrow(
      /aiReviewModelId must be a Claude API model id/,
    );
  });
});

describe('FRD-19 AI advisory reviewer (MonitoringStack)', () => {
  const app = new cdk.App();
  const stack = new MonitoringStack(app, 'FraudAdvisoryMonitoring', {
    env: { account: '123456789012', region: devConfig.region },
    envConfig: devConfig,
    apiUrl: `https://test.execute-api.${devConfig.region}.amazonaws.com`,
    apiId: 'testapi123',
  });
  const template = Template.fromStack(stack);

  test('one alarm counts the errors of both Lambdas and notifies the alarm topic', () => {
    const alarms = template.findResources('AWS::CloudWatch::Alarm', {
      Properties: { AlarmName: 'wereda-connect-dev-fraud-advisory-errors' },
    });
    const alarm = Object.values(alarms)[0];
    expect(alarm).toBeDefined();
    const props = alarm.Properties;
    expect(props.Threshold).toBe(1);
    expect(props.ComparisonOperator).toBe('GreaterThanOrEqualToThreshold');
    expect(props.TreatMissingData).toBe('notBreaching');
    expect(JSON.stringify(props.AlarmActions)).toMatch(/AlarmTopic/);
    const metrics = JSON.stringify(props.Metrics);
    expect(metrics).toContain('wereda-connect-dev-fraud-advisory"');
    expect(metrics).toContain('wereda-connect-dev-fraud-ai-reviewer');
    expect(metrics).toContain('cron + reviewer');
  });

  test('the cron log group feeds the FRD-16 signal metrics (its advisory rows count like any signal row)', () => {
    const filters = Object.values(template.findResources('AWS::Logs::MetricFilter'))
      .filter((f) => f.Properties.LogGroupName === '/aws/lambda/wereda-connect-dev-fraud-advisory')
      .map((f) => f.Properties.MetricTransformations[0].MetricName)
      .sort();
    expect(filters).toEqual(expect.arrayContaining(['FraudSignalsByType', 'FraudSignalsRecorded']));
  });
});
