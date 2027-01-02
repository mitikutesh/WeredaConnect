import { execFile } from 'child_process';
import * as fs from 'fs';
import * as os from 'os';
import * as path from 'path';
import * as cdk from 'aws-cdk-lib';
import { Annotations, Match, Template } from 'aws-cdk-lib/assertions';
import { DatabaseStack } from '../../lib/stacks/database-stack';
import { ApiStack } from '../../lib/stacks/api-stack';
import { GithubActionsStack } from '../../lib/stacks/github-actions-stack';
import { environments, EnvironmentConfig, resolveEnvironment } from '../../lib/config/environments';
import { deployedDevConfig, fullDevConfig } from '../helpers/dev-config';

// WC-281 (specs/contracts/lite-mode.md): the Lite release is the dev environment of the release/lite
// branch with paymentsEnabled and faydaEnabled false. These tests build the stacks from the dev entry
// as environments.ts declares it (`deployedDevConfig`), not from the full-dev baseline the other test
// files get (test/setup/full-dev-baseline.ts), and compare them with staging, which is not Lite.

type Resource = { Type: string; Properties: Record<string, any>; DependsOn?: string | string[] };
type TemplateJson = {
  Resources: Record<string, Resource>;
  Parameters?: Record<string, unknown>;
  Outputs?: Record<string, unknown>;
};

/**
 * What a test reads of one synthesized app: the two templates (plain JSON) and the error annotations
 * of the API stack. It holds no construct, so the app and its whole tree can be collected as soon as
 * `build` returns: an ApiStack tree is large, and the unit job runs under Node's default heap.
 */
interface Built {
  api: TemplateJson;
  database: TemplateJson;
  /** The messages of the error annotations on the API stack. */
  errors: string[];
}

/** Each build is its own app with the same stack ids, so two templates differ only by their config. */
function build(envConfig: EnvironmentConfig): Built {
  const app = new cdk.App();
  const env = { account: '123456789012', region: envConfig.region };
  const db = new DatabaseStack(app, 'LiteModeDb', { env, envConfig });
  const apiStack = new ApiStack(app, 'LiteModeApi', {
    env,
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
    transactionAuditTable: db.transactionAuditTable,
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
    uploadsBucket: db.uploadsBucket,
  });
  apiStack.addDependency(db);
  // One synth of the whole app, so the Database template carries the exports the API stack imports.
  const assembly = app.synth();
  return {
    api: assembly.getStackByName(apiStack.stackName).template as TemplateJson,
    database: assembly.getStackByName(db.stackName).template as TemplateJson,
    errors: Annotations.fromStack(apiStack)
      .findError('*', Match.anyValue())
      .map((found) => String(found.entry.data)),
  };
}

const ofType = (template: TemplateJson, type: string): Resource[] =>
  Object.values(template.Resources).filter((r) => r.Type === type);

const functionNames = (template: TemplateJson): string[] =>
  ofType(template, 'AWS::Lambda::Function')
    .map((r) => r.Properties.FunctionName)
    .filter((name): name is string => typeof name === 'string')
    .sort();

const routeKeys = (template: TemplateJson): string[] =>
  ofType(template, 'AWS::ApiGatewayV2::Route')
    .map((r) => r.Properties.RouteKey as string)
    .sort();

const ruleNames = (template: TemplateJson): string[] =>
  ofType(template, 'AWS::Events::Rule')
    .map((r) => r.Properties.Name as string)
    .sort();

function lambdaNamed(template: TemplateJson, name: string): Resource {
  const found = ofType(template, 'AWS::Lambda::Function').filter((r) => r.Properties.FunctionName === name);
  expect([name, found.length]).toEqual([name, 1]);
  return found[0];
}

const envOf = (template: TemplateJson, name: string): Record<string, unknown> =>
  lambdaNamed(template, name).Properties.Environment.Variables;

/** The server Lambdas: the .NET AOT binary on the custom runtime (the AI reviewer and CDK helpers are not). */
const serverLambdas = (template: TemplateJson): Resource[] =>
  ofType(template, 'AWS::Lambda::Function').filter((r) => r.Properties.Runtime === 'provided.al2023');

/** The filter patterns of the notifier's event source on the orders stream. */
function orderNotifyPatterns(template: TemplateJson): string[] {
  const mappings = Object.entries(template.Resources).filter(
    ([logicalId, r]) =>
      r.Type === 'AWS::Lambda::EventSourceMapping' &&
      logicalId.startsWith('OrderNotifyStreamFunction') &&
      JSON.stringify(r.Properties.EventSourceArn).includes('OrdersTable'),
  );
  expect(mappings).toHaveLength(1);
  return (mappings[0][1].Properties.FilterCriteria.Filters as Array<{ Pattern: string }>).map((f) => f.Pattern);
}

/** Logical ids a template points at (Ref, Fn::GetAtt, DependsOn) that it does not define. */
function danglingReferences(template: TemplateJson): string[] {
  const defined = new Set([...Object.keys(template.Resources), ...Object.keys(template.Parameters ?? {})]);
  const missing = new Set<string>();
  const visit = (node: unknown): void => {
    if (Array.isArray(node)) {
      node.forEach(visit);
      return;
    }
    if (node === null || typeof node !== 'object') {
      return;
    }
    const record = node as Record<string, unknown>;
    const ref = record['Ref'];
    if (typeof ref === 'string' && !ref.startsWith('AWS::') && !defined.has(ref)) {
      missing.add(ref);
    }
    const getAtt = record['Fn::GetAtt'];
    if (Array.isArray(getAtt) && typeof getAtt[0] === 'string' && !defined.has(getAtt[0])) {
      missing.add(getAtt[0]);
    }
    Object.values(record).forEach(visit);
  };
  visit(template.Resources);
  visit(template.Outputs ?? {});
  for (const resource of Object.values(template.Resources)) {
    for (const dependency of [resource.DependsOn ?? []].flat()) {
      if (!defined.has(dependency)) {
        missing.add(dependency);
      }
    }
  }
  return [...missing].sort();
}

type Statement = { Action: string | string[]; Resource: unknown };

/**
 * Every statement of the role policies under one construct id. A long default policy is split by CDK
 * into the inline policy and managed "overflow" policies, so both types are read.
 */
function roleStatements(template: TemplateJson, owner: string): Statement[] {
  const policies = Object.entries(template.Resources).filter(
    ([id, r]) => (r.Type === 'AWS::IAM::Policy' || r.Type === 'AWS::IAM::ManagedPolicy') && id.startsWith(`${owner}ServiceRole`),
  );
  expect([owner, policies.length]).toEqual([owner, expect.any(Number)]);
  expect(policies.length).toBeGreaterThanOrEqual(1);
  return policies.flatMap(([, r]) => r.Properties.PolicyDocument.Statement as Statement[]);
}

/** The actions a role has on the resources whose ARN names one table. */
const actionsOnTable = (statements: Statement[], table: string): string[] =>
  statements.filter((s) => JSON.stringify(s.Resource).includes(table)).flatMap((s) => [s.Action].flat());

const MONEY_LAMBDAS = ['escrow', 'escrow-cron', 'telebirr-webhook'];
const FAYDA_LAMBDAS = ['auth-fayda-verify', 'fayda-mock'];
const FAYDA_ROUTES = [
  'POST /auth/fayda-verify',
  'POST /auth/fayda-start',
  'POST /user/fayda-start',
  'POST /user/fayda-link',
];
const isMoneyRoute = (key: string) =>
  /^\S+ \/escrow\//.test(key) ||
  /^\S+ \/webhooks\/telebirr$/.test(key) ||
  /^\S+ \/admin\/(escrows|disputes|payouts|payments)(\/|$)/.test(key) ||
  key === 'GET /admin/analytics/revenue';
const isFaydaRoute = (key: string) => /^\S+ \/(auth|user)\/fayda-/.test(key);

describe('WC-281: the Lite flags in environments.ts', () => {
  test('dev is the Lite release: payments and Fayda off', () => {
    expect(deployedDevConfig.name).toBe('dev');
    expect(deployedDevConfig.region).toBe('eu-north-1');
    expect(deployedDevConfig.paymentsEnabled).toBe(false);
    expect(deployedDevConfig.faydaEnabled).toBe(false);
  });

  test('staging and prod do not set the flags, so both default to on', () => {
    for (const name of ['staging', 'prod']) {
      expect([name, environments[name].paymentsEnabled]).toEqual([name, undefined]);
      expect([name, environments[name].faydaEnabled]).toEqual([name, undefined]);
    }
  });

  test('Lite is not an environment of its own: dev, staging and prod only', () => {
    expect(Object.keys(environments).sort()).toEqual(['dev', 'prod', 'staging']);
  });

  test('the other test files get dev with the flags back on (full-dev baseline)', () => {
    expect(environments['dev']).toBe(fullDevConfig);
    expect(fullDevConfig).toEqual({ ...deployedDevConfig, paymentsEnabled: true, faydaEnabled: true });
  });
});

describe('WC-281: an unknown environment name never falls back to dev', () => {
  test('no name is dev; a known name is its own entry', () => {
    expect(resolveEnvironment(undefined).name).toBe('dev');
    expect(resolveEnvironment('').name).toBe('dev');
    expect(resolveEnvironment('staging')).toBe(environments['staging']);
    expect(resolveEnvironment('prod')).toBe(environments['prod']);
  });

  test.each(['lite', 'stagin', 'production', 'Dev', 'toString', '__proto__'])('%s is refused', (name) => {
    expect(() => resolveEnvironment(name)).toThrow(`Unknown environment '${name}'`);
  });

  test('the CDK app resolves its environment through resolveEnvironment only', () => {
    const bin = fs.readFileSync(path.join(__dirname, '../../bin/wereda-connect.ts'), 'utf8');
    expect(bin).toContain('resolveEnvironment(app.node.tryGetContext("environment"))');
    // The old line, `environments[envName] ?? environments["dev"]`, sent any unknown name to dev.
    expect(bin).not.toMatch(/\?\?\s*environments\[/);
    expect(bin).not.toMatch(/environments\[/);
  });

  test('the CDK app refuses the Monitoring stack in Lite and never builds it there', () => {
    const bin = fs.readFileSync(path.join(__dirname, '../../bin/wereda-connect.ts'), 'utf8');
    expect(bin).toContain('const liteStack = envConfig.paymentsEnabled === false;');
    expect(bin).toContain('const monitoringEnabled = monitoringAsked && !liteStack;');
    expect(bin).toMatch(/if \(liteStack && monitoringAsked\) \{\s*throw new Error\(/);
  });
});

describe('WC-281: the CDK app itself (bin/wereda-connect.ts), run as `cdk synth` runs it', () => {
  // The app is run in a child process, with the context `cdk -c name=value` would pass, so the real
  // entry point decides and the heap it needs is not this worker's. The child reads environments.ts
  // as it is on disk (no full-dev baseline there), so its dev is the dev this branch deploys.
  const infraDir = path.join(__dirname, '..', '..');

  interface AppRun {
    code: number;
    stderr: string;
    /** The ids of the stacks in the cloud assembly; empty when the app failed. */
    stacks: string[];
  }

  function runApp(context: Record<string, string>): Promise<AppRun> {
    const outdir = fs.mkdtempSync(path.join(os.tmpdir(), 'wc-lite-app-'));
    return new Promise((resolve) => {
      execFile(
        process.execPath,
        ['-r', 'ts-node/register', path.join('bin', 'wereda-connect.ts')],
        {
          cwd: infraDir,
          env: {
            ...process.env,
            CI: 'true',
            // Type errors are the linter's to find (npm run lint): the child only has to run the app.
            TS_NODE_TRANSPILE_ONLY: 'true',
            CDK_CONTEXT_JSON: JSON.stringify(context),
            CDK_OUTDIR: outdir,
            CDK_DEFAULT_ACCOUNT: '123456789012',
            // Jest's own flags (coverage, heap size) are not the child's.
            NODE_OPTIONS: '',
          },
          maxBuffer: 16 * 1024 * 1024,
        },
        (error, _stdout, stderr) => {
          let stacks: string[] = [];
          const manifest = path.join(outdir, 'manifest.json');
          if (!error && fs.existsSync(manifest)) {
            const artifacts = JSON.parse(fs.readFileSync(manifest, 'utf8')).artifacts as Record<
              string,
              { type: string }
            >;
            stacks = Object.entries(artifacts)
              .filter(([, artifact]) => artifact.type === 'aws:cloudformation:stack')
              .map(([id]) => id)
              .sort();
          }
          fs.rmSync(outdir, { recursive: true, force: true });
          const code = error ? (typeof error.code === 'number' ? error.code : 1) : 0;
          resolve({ code, stderr, stacks });
        },
      );
    });
  }

  let asDeployed: AppRun;
  let monitoringAsked: AppRun;

  beforeAll(async () => {
    [asDeployed, monitoringAsked] = await Promise.all([
      runApp({ environment: 'dev' }),
      runApp({ environment: 'dev', monitoringEnabled: 'true' }),
    ]);
  }, 240_000);

  test('the Lite dev app synthesizes, and without the Monitoring stack', () => {
    expect([asDeployed.code, asDeployed.stderr.split('\n').filter((line) => /Error/.test(line))]).toEqual([0, []]);
    expect(asDeployed.stacks).toEqual([
      'WeredaConnect-dev-API',
      'WeredaConnect-dev-Certificate',
      'WeredaConnect-dev-Database',
      'WeredaConnect-dev-GithubActions',
      'WeredaConnect-dev-Web',
    ]);
    expect(asDeployed.stacks.filter((id) => /monitoring/i.test(id))).toEqual([]);
  });

  test('the Lite dev app refuses -c monitoringEnabled=true: it fails and writes no stack', () => {
    expect(monitoringAsked.code).not.toBe(0);
    expect(monitoringAsked.stderr).toContain(
      "The Monitoring stack cannot be deployed while paymentsEnabled is false (environment 'dev')",
    );
    expect(monitoringAsked.stacks).toEqual([]);
  });
});

describe('WC-281: the dev (Lite) API stack', () => {
  let lite: Built;
  let full: Built;

  // Each of the two stacks is built once for the whole block and let go when it ends.
  beforeAll(() => {
    lite = build(deployedDevConfig);
    full = build(fullDevConfig);
  });

  afterAll(() => {
    lite = undefined as unknown as Built;
    full = undefined as unknown as Built;
  });

  test('has no escrow, escrow-cron, telebirr-webhook or Fayda Lambda', () => {
    const names = functionNames(lite.api);
    for (const suffix of [...MONEY_LAMBDAS, ...FAYDA_LAMBDAS]) {
      expect(names).not.toContain(`wereda-connect-dev-${suffix}`);
    }
    expect(names.filter((n) => /escrow|telebirr|fayda/.test(n))).toEqual([]);
    // Their log groups go with them.
    const logGroups = ofType(lite.api, 'AWS::Logs::LogGroup').map((r) => r.Properties.LogGroupName as string);
    expect(logGroups.filter((n) => /escrow|telebirr|fayda/.test(n))).toEqual([]);
  });

  test('the full dev stack has them, so the flags are what removes them', () => {
    const names = functionNames(full.api);
    for (const suffix of ['escrow', 'escrow-cron', 'auth-fayda-verify', 'fayda-mock']) {
      expect(names).toContain(`wereda-connect-dev-${suffix}`);
    }
  });

  test('keeps every other Lambda of the full stack', () => {
    const removed = [...MONEY_LAMBDAS, ...FAYDA_LAMBDAS].map((s) => `wereda-connect-dev-${s}`);
    expect(functionNames(lite.api)).toEqual(functionNames(full.api).filter((n) => !removed.includes(n)));
  });

  test('has no /escrow/*, webhook, Fayda or admin money route', () => {
    const keys = routeKeys(lite.api);
    expect(keys.filter(isMoneyRoute)).toEqual([]);
    expect(keys.filter(isFaydaRoute)).toEqual([]);
    for (const key of FAYDA_ROUTES) {
      expect(keys).not.toContain(key);
    }
    expect(keys.filter((k) => /escrow|fayda|telebirr|payout|dispute|payment|revenue/.test(k))).toEqual([]);
  });

  test('keeps every other route of the full stack and adds POST /contact/reveal', () => {
    const fullKeys = routeKeys(full.api);
    // The full stack has the routes Lite removes, and no contact reveal.
    expect(fullKeys.filter(isMoneyRoute).length).toBeGreaterThanOrEqual(19);
    expect(fullKeys.filter(isFaydaRoute).sort()).toEqual([...FAYDA_ROUTES].sort());
    expect(fullKeys).not.toContain('POST /contact/reveal');
    const kept = fullKeys.filter((k) => !isMoneyRoute(k) && !isFaydaRoute(k));
    expect(routeKeys(lite.api)).toEqual([...kept, 'POST /contact/reveal'].sort());
    // The marketplace and the admin pages that are not about money are still there.
    for (const key of ['POST /sync', 'GET /crops', 'GET /trips', 'GET /orders', 'POST /auth/register',
      'POST /auth/verify-otp', 'GET /admin/users', 'GET /admin/transactions', 'GET /admin/listing-reports']) {
      expect(routeKeys(lite.api)).toContain(key);
    }
  });

  test('has no escrow or Telebirr schedule and keeps the others', () => {
    const names = ruleNames(lite.api);
    expect(names.filter((n) => /escrow|telebirr/.test(n))).toEqual([]);
    expect(ruleNames(full.api).filter((n) => /escrow-cron/.test(n))).toHaveLength(3);
    expect(names).toEqual(ruleNames(full.api).filter((n) => !/escrow|telebirr/.test(n)));
    expect(names).toContain('wereda-connect-dev-order-cron-hourly');
  });

  test('points at no resource that was removed', () => {
    expect(danglingReferences(lite.api)).toEqual([]);
    expect(danglingReferences(full.api)).toEqual([]);
    expect(Object.keys(lite.api.Resources).length).toBeLessThan(Object.keys(full.api.Resources).length);
  });

  test('synthesizes without an error annotation', () => {
    expect(lite.errors).toEqual([]);
  });

  test('POST /contact/reveal is behind the mobile authorizer, on the sync Lambda', () => {
    const route = (key: string) => {
      const found = ofType(lite.api, 'AWS::ApiGatewayV2::Route').filter((r) => r.Properties.RouteKey === key);
      expect([key, found.length]).toEqual([key, 1]);
      return found[0].Properties;
    };
    const reveal = route('POST /contact/reveal');
    const profile = route('GET /user/profile');
    expect(reveal.AuthorizationType).toBe('JWT');
    // The same authorizer and the same integration as GET /user/profile: the user pool, the sync Lambda.
    expect(reveal.AuthorizerId).toEqual(profile.AuthorizerId);
    expect(reveal.AuthorizerId).not.toEqual(route('GET /admin/users').AuthorizerId);
    expect(reveal.Target).toEqual(profile.Target);
    expect(reveal.Target).toEqual(route('POST /sync').Target);
    expect(reveal.Target).not.toEqual(route('GET /crops').Target);
  });

  test('the sync Lambda has the table names and grants the reveal needs, and the crops Lambda gained none', () => {
    const env = envOf(lite.api, 'wereda-connect-dev-sync');
    for (const name of ['CROPS_TABLE', 'TRIPS_TABLE', 'USERS_TABLE', 'RATE_LIMITS_TABLE', 'TRANSACTION_AUDIT_TABLE']) {
      expect([name, env[name]]).toEqual([name, expect.anything()]);
    }
    const cropsEnv = envOf(lite.api, 'wereda-connect-dev-crops');
    for (const name of ['TRIPS_TABLE', 'USERS_TABLE', 'RATE_LIMITS_TABLE', 'TRANSACTION_AUDIT_TABLE']) {
      expect([name, cropsEnv[name]]).toEqual([name, undefined]);
    }

    const statements = roleStatements(lite.api, 'SyncFunction');
    const actionsOn = (table: string): string[] => actionsOnTable(statements, table);
    for (const table of ['CropsTable', 'TripsTable', 'UsersTable']) {
      expect([table, actionsOn(table)]).toEqual([table, expect.arrayContaining(['dynamodb:GetItem', 'dynamodb:Query'])]);
    }
    expect(actionsOn('RateLimitsTable')).toEqual(
      expect.arrayContaining(['dynamodb:GetItem', 'dynamodb:PutItem', 'dynamodb:UpdateItem']),
    );
    expect(actionsOn('TransactionAuditTable')).toEqual(expect.arrayContaining(['dynamodb:PutItem']));
  });

  test('account deletion can cancel the user\'s open requests: ORDERS_TABLE and UpdateItem on orders', () => {
    for (const [suffix, owner] of [
      ['account-deletion', 'AccountDeletionFunction'],
      ['account-deletion-sweep', 'AccountDeletionSweepFunction'],
    ]) {
      expect(envOf(lite.api, `wereda-connect-dev-${suffix}`).ORDERS_TABLE).toBeDefined();
      const actions = actionsOnTable(roleStatements(lite.api, owner), 'OrdersTable');
      expect([owner, actions]).toEqual([
        owner,
        expect.arrayContaining(['dynamodb:Query', 'dynamodb:GetItem', 'dynamodb:UpdateItem']),
      ]);
    }
  });

  test('the order notifier is one of the Lambdas with PAYMENTS_ENABLED=false', () => {
    expect(envOf(lite.api, 'wereda-connect-dev-order-notify-stream').PAYMENTS_ENABLED).toBe('false');
  });

  test('the sync Lambda carries the three Lite flags', () => {
    const env = envOf(lite.api, 'wereda-connect-dev-sync');
    expect(env.PAYMENTS_ENABLED).toBe('false');
    expect(env.FAYDA_REQUIRED).toBe('false');
    expect(env.COMMITMENTS_ENABLED).toBe('false');
  });

  test('every server Lambda carries the three Lite flags', () => {
    const lambdas = serverLambdas(lite.api);
    expect(lambdas.length).toBeGreaterThanOrEqual(25);
    for (const fn of lambdas) {
      const env = fn.Properties.Environment.Variables;
      expect([fn.Properties.FunctionName, env.PAYMENTS_ENABLED, env.FAYDA_REQUIRED, env.COMMITMENTS_ENABLED]).toEqual([
        fn.Properties.FunctionName,
        'false',
        'false',
        'false',
      ]);
    }
    for (const suffix of ['sync', 'orders', 'order-cron', 'crops', 'trips', 'messages', 'auth-register',
      'auth-verify-otp', 'admin', 'account-deletion', 'account-deletion-sweep', 'deliveries', 'notifications',
      'order-notify-stream', 'message-stream', 'crop-match-stream', 'reputation-stream', 'match', 'ratings']) {
      expect(functionNames(lite.api)).toContain(`wereda-connect-dev-${suffix}`);
    }
  });

  test('COMMITMENTS_ENABLED is forced off although the dev entry still says on', () => {
    expect(deployedDevConfig.commitmentsEnabled).toBe(true);
    expect(envOf(full.api, 'wereda-connect-dev-sync').COMMITMENTS_ENABLED).toBe('true');
    expect(envOf(lite.api, 'wereda-connect-dev-sync').COMMITMENTS_ENABLED).toBe('false');
  });

  test('the notifier gets the INSERT of an order as well as its MODIFY', () => {
    expect(orderNotifyPatterns(lite.api).map((p) => JSON.parse(p)).sort((a, b) => a.eventName[0].localeCompare(b.eventName[0])))
      .toEqual([{ eventName: ['INSERT'] }, { eventName: ['MODIFY'] }]);
    expect(orderNotifyPatterns(full.api).map((p) => JSON.parse(p))).toEqual([{ eventName: ['MODIFY'] }]);
  });

  test('register and verify-otp keep the Fayda signing secret: it is the OTP HMAC key', () => {
    for (const suffix of ['auth-register', 'auth-verify-otp']) {
      const name = `wereda-connect-dev-${suffix}`;
      expect([name, envOf(lite.api, name).FAYDA_SIGNING_SECRET_ARN]).toEqual([
        name,
        '/wereda-connect-dev/fayda/signing-secret',
      ]);
      expect(envOf(lite.api, name).FAYDA_SIGNING_SECRET_ARN).toEqual(envOf(full.api, name).FAYDA_SIGNING_SECRET_ARN);
    }
    const policies = Template.fromJSON(lite.api).findResources('AWS::IAM::Policy');
    for (const owner of ['RegisterFunction', 'VerifyOtpFunction']) {
      const own = Object.entries(policies).filter(([id]) => id.startsWith(owner));
      expect(own).toHaveLength(1);
      expect(JSON.stringify(own[0][1])).toContain('parameter/wereda-connect-dev/fayda/signing-secret');
    }
  });

  test('the Lambdas that remain keep the escrow and payments table names and grants', () => {
    const tables = ['ESCROWS_TABLE', 'ESCROW_AUDIT_TABLE', 'ESCROW_IDEMPOTENCY_TABLE', 'TRANSACTION_AUDIT_TABLE'];
    for (const suffix of ['account-deletion', 'account-deletion-sweep', 'admin']) {
      const name = `wereda-connect-dev-${suffix}`;
      for (const variable of tables) {
        expect([name, variable, envOf(lite.api, name)[variable]]).toEqual([
          name,
          variable,
          envOf(full.api, name)[variable],
        ]);
        expect(envOf(lite.api, name)[variable]).toBeDefined();
      }
    }
    expect(envOf(lite.api, 'wereda-connect-dev-admin').PAYMENTS_TABLE).toBeDefined();
    expect(envOf(lite.api, 'wereda-connect-dev-admin').ESCROW_LEDGER_TABLE).toBeDefined();
    expect(envOf(lite.api, 'wereda-connect-dev-sync').ESCROWS_TABLE).toBeDefined();
    expect(envOf(lite.api, 'wereda-connect-dev-sync').ESCROW_AUDIT_TABLE).toBeDefined();

    // Only the three Lite variables differ on a Lambda that is in both stacks, and every role
    // policy of such a Lambda is the full stack's, statement for statement.
    const liteFlags = ['PAYMENTS_ENABLED', 'FAYDA_REQUIRED', 'COMMITMENTS_ENABLED'];
    for (const name of functionNames(lite.api)) {
      const without = (env: Record<string, unknown>) =>
        Object.fromEntries(Object.entries(env).filter(([k]) => !liteFlags.includes(k)));
      expect([name, without(envOf(lite.api, name))]).toEqual([name, without(envOf(full.api, name))]);
    }
    const policiesOf = (template: TemplateJson) =>
      Object.entries(template.Resources).filter(
        ([, r]) => r.Type === 'AWS::IAM::Policy' || r.Type === 'AWS::IAM::ManagedPolicy',
      );
    expect(policiesOf(lite.api).length).toBeGreaterThan(25);
    for (const [id, policy] of policiesOf(lite.api)) {
      expect([id, policy]).toEqual([id, full.api.Resources[id]]);
    }
  });

  test('the escrow, payments, ledger, audit and idempotency tables are untouched', () => {
    expect(lite.database.Resources).toEqual(full.database.Resources);
    const names = ofType(lite.database, 'AWS::DynamoDB::Table').map((r) => r.Properties.TableName as string);
    for (const table of ['escrows', 'escrow-audit', 'escrow-ledger', 'escrow-idempotency', 'payments',
      'transaction-audit']) {
      expect(names).toContain(`wereda-connect-dev-${table}`);
    }
    expect(names).toHaveLength(24);
  });

  test('the Database stack keeps every export the deployed API stack imports', () => {
    // CloudFormation refuses to delete an export another stack still imports, and the Database
    // stack deploys before the API stack: an export that Lite dropped would fail the first deploy.
    expect(Object.keys(lite.database.Outputs ?? {}).sort()).toEqual(Object.keys(full.database.Outputs ?? {}).sort());
  });
});

describe('WC-281: a stack that is not Lite is as before (staging)', () => {
  let staging: Built;

  beforeAll(() => {
    staging = build(environments['staging']);
  });

  afterAll(() => {
    staging = undefined as unknown as Built;
  });

  test('has the escrow, escrow-cron and Fayda verify Lambdas', () => {
    const names = functionNames(staging.api);
    for (const suffix of ['escrow', 'escrow-cron', 'auth-fayda-verify']) {
      expect(names).toContain(`wereda-connect-staging-${suffix}`);
    }
  });

  test('has the escrow, Fayda and admin money routes, and no contact reveal', () => {
    const keys = routeKeys(staging.api);
    for (const key of ['POST /escrow/initiate', 'POST /escrow/order-checkout', 'GET /escrow/{id}',
      'GET /escrow/history', 'GET /admin/escrows', 'GET /admin/disputes', 'GET /admin/payouts/manual',
      'GET /admin/payments/unapplied', 'GET /admin/analytics/revenue', ...FAYDA_ROUTES]) {
      expect(keys).toContain(key);
    }
    expect(keys.filter((k) => k.includes('/contact/'))).toEqual([]);
  });

  test('has the three escrow-cron schedules', () => {
    expect(ruleNames(staging.api).filter((n) => /escrow-cron/.test(n))).toEqual([
      'wereda-connect-staging-escrow-cron-hourly',
      'wereda-connect-staging-escrow-cron-ledger',
      'wereda-connect-staging-escrow-cron-reconciliation',
    ]);
  });

  test('no Lambda carries PAYMENTS_ENABLED or FAYDA_REQUIRED, and COMMITMENTS_ENABLED is as configured', () => {
    for (const fn of ofType(staging.api, 'AWS::Lambda::Function')) {
      const env = fn.Properties.Environment?.Variables ?? {};
      expect([fn.Properties.FunctionName, 'PAYMENTS_ENABLED' in env, 'FAYDA_REQUIRED' in env]).toEqual([
        fn.Properties.FunctionName,
        false,
        false,
      ]);
    }
    expect(environments['staging'].commitmentsEnabled).toBeUndefined();
    expect(envOf(staging.api, 'wereda-connect-staging-sync').COMMITMENTS_ENABLED).toBe('false');
    // Only the Lambdas that read the flag have it, as before (the crops Lambda does not).
    expect('COMMITMENTS_ENABLED' in envOf(staging.api, 'wereda-connect-staging-crops')).toBe(false);
  });

  test('the notifier reads the orders stream on MODIFY only', () => {
    expect(orderNotifyPatterns(staging.api).map((p) => JSON.parse(p))).toEqual([{ eventName: ['MODIFY'] }]);
  });

  test('setting both flags to true is the same stack as leaving them out', () => {
    const explicit = build({ ...environments['staging'], paymentsEnabled: true, faydaEnabled: true });
    expect(explicit.api).toEqual(staging.api);
    expect(explicit.database).toEqual(staging.database);
  });
});

describe('WC-281: each flag on its own', () => {
  test('payments off, Fayda on: the Fayda Lambda and routes stay, FAYDA_REQUIRED is not set', () => {
    const built = build({ ...fullDevConfig, paymentsEnabled: false });
    const names = functionNames(built.api);
    expect(names).toContain('wereda-connect-dev-auth-fayda-verify');
    expect(names).toContain('wereda-connect-dev-fayda-mock');
    expect(names).not.toContain('wereda-connect-dev-escrow');
    expect(routeKeys(built.api)).toEqual(expect.arrayContaining(FAYDA_ROUTES));
    expect(routeKeys(built.api)).toContain('POST /contact/reveal');
    const env = envOf(built.api, 'wereda-connect-dev-sync');
    expect([env.PAYMENTS_ENABLED, env.COMMITMENTS_ENABLED, 'FAYDA_REQUIRED' in env]).toEqual(['false', 'false', false]);
    expect(danglingReferences(built.api)).toEqual([]);
  });

  test('Fayda off, payments on: the escrow Lambdas and routes stay, PAYMENTS_ENABLED is not set', () => {
    const built = build({ ...fullDevConfig, faydaEnabled: false });
    const names = functionNames(built.api);
    expect(names).toContain('wereda-connect-dev-escrow');
    expect(names).toContain('wereda-connect-dev-escrow-cron');
    expect(names).not.toContain('wereda-connect-dev-auth-fayda-verify');
    expect(names).not.toContain('wereda-connect-dev-fayda-mock');
    expect(routeKeys(built.api)).toContain('POST /escrow/initiate');
    expect(routeKeys(built.api).filter(isFaydaRoute)).toEqual([]);
    expect(routeKeys(built.api)).not.toContain('POST /contact/reveal');
    const env = envOf(built.api, 'wereda-connect-dev-sync');
    expect([env.FAYDA_REQUIRED, env.COMMITMENTS_ENABLED, 'PAYMENTS_ENABLED' in env]).toEqual(['false', 'true', false]);
    expect(orderNotifyPatterns(built.api).map((p) => JSON.parse(p))).toEqual([{ eventName: ['MODIFY'] }]);
    expect(danglingReferences(built.api)).toEqual([]);
  });

  test('production refuses either flag off', () => {
    for (const flags of [{ paymentsEnabled: false }, { faydaEnabled: false }]) {
      const { errors } = build({ ...environments['prod'], ...flags });
      expect([flags, errors]).toEqual([
        flags,
        expect.arrayContaining([
          expect.stringMatching(/paymentsEnabled and faydaEnabled cannot be false in a production environment/),
        ]),
      ]);
    }
    expect(build(environments['prod']).errors.filter((e) => /paymentsEnabled and faydaEnabled/.test(e))).toEqual([]);
  });

  test('the live Telebirr gateway is refused without payments', () => {
    const { errors } = build({ ...deployedDevConfig, enableTelebirrLive: true });
    expect(errors).toEqual(
      expect.arrayContaining([
        expect.stringMatching(/enableTelebirrLive cannot be on while paymentsEnabled is false/),
      ]),
    );
  });
});

describe('WC-281: the deploy role trust', () => {
  function trustedSubjects(envConfig: EnvironmentConfig): unknown {
    const app = new cdk.App();
    const stack = new GithubActionsStack(app, `LiteTrust-${envConfig.name}`, {
      env: { account: '123456789012', region: envConfig.region },
      envConfig,
      githubRepo: 'mitikutesh/WeredaConnect',
      websiteBucketName: `wereda-connect-${envConfig.name}-website`,
      webappBucketName: `wereda-connect-${envConfig.name}-webapp`,
      adminBucketName: `wereda-connect-${envConfig.name}-admin`,
      websiteDistributionId: 'ELITE001',
      webappDistributionId: 'ELITE002',
      adminDistributionId: 'ELITE003',
    });
    const roles = Object.values(Template.fromStack(stack).findResources('AWS::IAM::Role'));
    expect(roles).toHaveLength(1);
    const statements = roles[0].Properties.AssumeRolePolicyDocument.Statement;
    expect(statements).toHaveLength(1);
    expect(Object.keys(statements[0].Condition)).toEqual(['StringEquals']);
    expect(statements[0].Condition.StringEquals['token.actions.githubusercontent.com:aud']).toBe('sts.amazonaws.com');
    return statements[0].Condition.StringEquals['token.actions.githubusercontent.com:sub'];
  }

  test('the dev (Lite) role trusts main and release/lite, each only with the dev GitHub environment', () => {
    expect(trustedSubjects(deployedDevConfig)).toEqual([
      'repo:mitikutesh/WeredaConnect:environment:dev:ref:refs/heads/main',
      'repo:mitikutesh/WeredaConnect:environment:dev:ref:refs/heads/release/lite',
    ]);
  });

  test.each(['staging', 'prod'])('the %s role trusts main only', (name) => {
    expect(trustedSubjects(environments[name])).toBe(
      `repo:mitikutesh/WeredaConnect:environment:${name}:ref:refs/heads/main`,
    );
  });

  test('a dev that is not Lite trusts the same two branches, so a deploy from main does not lock release/lite out', () => {
    expect(trustedSubjects(fullDevConfig)).toEqual([
      'repo:mitikutesh/WeredaConnect:environment:dev:ref:refs/heads/main',
      'repo:mitikutesh/WeredaConnect:environment:dev:ref:refs/heads/release/lite',
    ]);
  });
});

describe('WC-281: the deploy workflows on the release/lite branch', () => {
  const repo = path.join(__dirname, '..', '..', '..');
  const workflow = (name: string) => fs.readFileSync(path.join(repo, '.github', 'workflows', name), 'utf8');
  const deployWorkflows = ['deploy-server.yml', 'deploy-webapp.yml', 'deploy-admin.yml', 'deploy-website.yml'];

  // The owner's decision (2026-12-27): a commit on release/lite is deployed to dev by CI, as a commit
  // on main is. Since the 2027-01-01 audit the website is part of it: main's site sells escrow and
  // Fayda, so it must not be deployed over the Lite one either.
  const pauseLine =
    "    if: ${{ github.event_name != 'push' || github.ref != 'refs/heads/main' || vars.DEV_AUTO_DEPLOY_PAUSED != 'true' }}";

  test.each(deployWorkflows)('%s deploys on a push to its branches, and only the main pause is tied to a branch', (name) => {
    const text = workflow(name);
    const pushBranches = [...text.matchAll(/^  push:\n    branches: \[([^\]]*)\]/gm)].map((m) => m[1].trim());
    expect([name, pushBranches]).toEqual([name, ['main, release/lite']]);
    expect(text).toMatch(/^  workflow_dispatch:/m);
    // The pause stops a push to main only (DEV_AUTO_DEPLOY_PAUSED), never one to release/lite.
    expect(text.split('\n').filter((line) => line === pauseLine)).toHaveLength(1);
    // Apart from that line no step or job is tied to a branch, so both branches do the same work.
    const rest = text.split('\n').filter((line) => line !== pauseLine).join('\n');
    expect(rest).not.toMatch(/github\.ref(_name)? *[!=]=/);
    expect(rest).not.toContain('refs/heads/');
  });

  test('deploy-server reads the Lite flags from the CDK config before it has AWS credentials', () => {
    const text = workflow('deploy-server.yml');
    const flags = text.indexOf('- name: Read the Lite flags of this environment');
    expect(flags).toBeGreaterThan(text.indexOf('- name: Install CDK dependencies'));
    expect(flags).toBeLessThan(text.indexOf('- name: Configure AWS credentials'));
    expect(text).toContain('resolveEnvironment(process.env.DEPLOY_ENV)');
    expect(text).toContain('console.log(`payments=${config.paymentsEnabled !== false}`);');
  });

  test('deploy-server invokes escrow-cron only where payments are on', () => {
    const text = workflow('deploy-server.yml');
    const step = text.slice(text.indexOf('- name: Park legacy trucker legs'));
    expect(step).toContain('wereda-connect-${{ github.event.inputs.environment || \'dev\' }}-escrow-cron');
    expect(step.split('\n')[1].trim()).toBe(
      "if: ${{ !cancelled() && steps.cdk_deploy.outcome == 'success' && steps.lite.outputs.payments == 'true' }}",
    );
    // The only place a deploy workflow names a Lambda that Lite does not deploy.
    for (const name of deployWorkflows) {
      const lines = workflow(name)
        .split('\n')
        .filter((line) => !line.trim().startsWith('#'))
        .filter((line) => /-(escrow|escrow-cron|telebirr-webhook|auth-fayda-verify|fayda-mock)\b/.test(line));
      expect([name, lines.length]).toEqual([name, name === 'deploy-server.yml' ? 1 : 0]);
    }
  });

  test('the dev web build is a Lite build exactly while the dev config is Lite', () => {
    const lite = deployedDevConfig.paymentsEnabled === false && deployedDevConfig.faydaEnabled === false;
    expect(lite).toBe(true);
    expect(workflow('deploy-webapp.yml')).toContain(
      "--dart-define=LITE=${{ (github.event.inputs.environment || 'dev') == 'dev' }}",
    );
    const deployScript = fs.readFileSync(path.join(repo, 'scripts', 'deploy.sh'), 'utf8');
    expect(deployScript).toMatch(/if \[\[ "\$ENV" == "dev" \]\]; then\n  DART_DEFINES="\$DART_DEFINES --dart-define=LITE=true"/);
  });

  test('the dev admin build is a Lite build exactly while the dev config is Lite', () => {
    expect(deployedDevConfig.paymentsEnabled === false && deployedDevConfig.faydaEnabled === false).toBe(true);
    // The same test as the web app's LITE define: the string true for dev, false for staging and prod.
    const lines = workflow('deploy-admin.yml')
      .split('\n')
      .map((line) => line.trim())
      .filter((line) => !line.startsWith('#') && line.includes('VITE_LITE'));
    expect(lines).toEqual([
      "VITE_LITE: ${{ (github.event.inputs.environment || 'dev') == 'dev' && 'true' || 'false' }}",
    ]);
  });

  // Edition identity (lite-mode.md section 10): a dev build names itself Lite and carries its
  // version and commit, in the same steps that make it a Lite build.
  test('the dev web and admin builds carry the Lite name, the version and the commit', () => {
    const webapp = workflow('deploy-webapp.yml');
    expect(webapp).toContain('--dart-define=APP_VERSION="$APP_VERSION"');
    expect(webapp).toContain('--dart-define=BUILD_SHA="${GITHUB_SHA::7}"');
    // The manifest and the page are renamed only for the environment that is Lite, before the build.
    const rename = webapp.indexOf('- name: Name the Lite build');
    const build = webapp.indexOf('- name: Build Flutter web');
    expect(rename).toBeGreaterThan(-1);
    expect(rename).toBeLessThan(build);
    expect(webapp.slice(rename, build)).toContain("if: ${{ (github.event.inputs.environment || 'dev') == 'dev' }}");
    expect(workflow('deploy-admin.yml')).toContain('VITE_BUILD_SHA: ${{ github.sha }}');
    const deployScript = fs.readFileSync(path.join(repo, 'scripts', 'deploy.sh'), 'utf8');
    expect(deployScript).toContain('--dart-define=APP_VERSION=$APP_VERSION --dart-define=BUILD_SHA=$BUILD_SHA');
  });

  test('the admin e2e leaves the money routes out for a Lite stack', () => {
    expect(workflow('deploy-server.yml')).toContain("${{ steps.lite.outputs.payments != 'true' && '--lite' || '' }}");
    const script = fs.readFileSync(path.join(repo, 'scripts', 'e2e_admin.py'), 'utf8');
    expect(script).toContain('ap.add_argument("--lite", action="store_true"');
    expect(script).toContain(
      'LITE_REMOVED_PREFIXES = ("/admin/escrows", "/admin/disputes", "/admin/payouts", "/admin/payments")',
    );
    expect(script).toContain('LITE_REMOVED_PATHS = ("/admin/analytics/revenue",)');
  });
});

describe('WC-281: the Lite marketing website (2027-01-01 audit)', () => {
  const repo = path.join(__dirname, '..', '..', '..');
  const read = (...parts: string[]) => fs.readFileSync(path.join(repo, ...parts), 'utf8');
  const locales = ['en', 'am', 'om'];
  const copy = (locale: string) => JSON.parse(read('website', 'src', 'i18n', `${locale}.json`)) as Record<string, any>;

  const strings = (value: unknown, at = ''): [string, string][] => {
    if (typeof value === 'string') return [[at, value]];
    if (Array.isArray(value)) return value.flatMap((item, index) => strings(item, `${at}[${index}]`));
    if (value && typeof value === 'object') {
      return Object.entries(value).flatMap(([key, item]) => strings(item, at ? `${at}.${key}` : key));
    }
    return [];
  };

  test('the three languages hold the same keys', () => {
    const keys = (locale: string) => strings(copy(locale)).map(([at]) => at).sort();
    expect(keys('am')).toEqual(keys('en'));
    expect(keys('om')).toEqual(keys('en'));
  });

  test.each(locales)('%s: no escrow or Telebirr promise, and nothing main removed as unsupported', (locale) => {
    const text = copy(locale);
    const banned = /escrow|telebirr|ቴሌብር|ኤስክሮ|ኢስክሮ|eskiroo|iskiroo|voice-to-text|formspree/i;
    expect(strings(text).filter(([, value]) => banned.test(value))).toEqual([]);
    // PR #581 on main: invented testimonials and unsourced figures.
    expect(text.testimonials).toBeUndefined();
    expect(text.stats).toBeUndefined();
    expect(text.about.stat1.value).toBe('3');
    // Fayda is named only where an account of the earlier full app may still hold a link.
    const fayda = strings(text).filter(([, value]) => /fayda/i.test(value)).map(([at]) => at);
    expect(fayda).toEqual(['deleteAccount.deleted.items[7]', 'privacyPolicy.collect.items[9]']);
  });

  test.each(locales)('%s: the privacy and delete-account pages carry the Lite disclosures', (locale) => {
    const { privacyPolicy, deleteAccount } = copy(locale);
    // Ten kinds of data (photos, ratings, phone number requests, device id and IP among them).
    expect(privacyPolicy.collect.items).toHaveLength(10);
    // Other users, AWS, Google, Anthropic, staff, authorities.
    expect(privacyPolicy.share.items).toHaveLength(6);
    expect(privacyPolicy.share.items.join(' ')).toMatch(/Amazon Web Services/);
    expect(privacyPolicy.share.items.join(' ')).toMatch(/Firebase/);
    expect(privacyPolicy.share.items.join(' ')).toMatch(/Anthropic/);
    for (const section of ['storage', 'browser', 'device', 'rights', 'retention']) {
      expect([section, typeof privacyPolicy[section].text]).toEqual([section, 'string']);
    }
    expect(deleteAccount.deleted.items).toHaveLength(8);
  });

  test('the privacy policy shares a request phone only after the farmer accepts (lite-mode.md section 3)', () => {
    const { privacyPolicy, deleteAccount } = copy('en');
    const others = privacyPolicy.share.items[0] as string;
    expect(others).toContain('only after the farmer has accepted it');
    expect(others).toContain('blocked');
    expect(JSON.stringify(privacyPolicy)).not.toContain('once a buyer sends a request');
    expect(privacyPolicy.storage.text).toContain('outside Ethiopia');
    // lite-mode.md section 2 (1.1.1): an order the full app took money for still blocks deletion.
    expect(deleteAccount.blocked.text).not.toContain('Nothing blocks deletion');
    expect(deleteAccount.blocked.text).toContain('has to be finished or cancelled first');
    // lite-mode.md 1.1.1: Lite refuses every status write on such an order, so the page points to support.
    expect(deleteAccount.blocked.text).toContain('write to us');
    // AccountDeletionService.ScrubRatingsAsync (account-deletion.md 1.8.2): the comment goes from every
    // rating the person received or wrote, as a buyer or as a farmer. The stars stay.
    expect(deleteAccount.deleted.items[4]).toBe(
      'The comments on the ratings you gave and on the ratings you received',
    );
    expect(deleteAccount.kept.text).toContain('without their comments');
  });

  test('the site offers the APK only once version.json is there, and the web app always', () => {
    const cta = read('website', 'src', 'components', 'DownloadCTA.astro');
    const apkLink = cta.slice(cta.indexOf('href={apkPath}'), cta.indexOf('{t(locale, \'downloadCta.download\')}'));
    expect(apkLink).toContain('data-apk-only');
    expect(apkLink).toMatch(/\n\s+hidden\n/);
    expect(cta).toContain("import.meta.env.PUBLIC_WEB_APP_URL || 'https://app.weredaconnect.com/'");
    // The script shows the download only after it has read a version.
    expect(cta.indexOf('if (!version) return;')).toBeGreaterThan(-1);
    expect(cta.indexOf("querySelectorAll<HTMLElement>('[data-apk-only]')")).toBeGreaterThan(
      cta.indexOf('if (!version) return;'),
    );
    const workflow = read('.github', 'workflows', 'deploy-website.yml');
    expect(workflow).toContain(
      "PUBLIC_WEB_APP_URL: ${{ (github.event.inputs.environment || 'dev') == 'prod' && 'https://app.weredaconnect.com/' || format('https://{0}-app.weredaconnect.com/', github.event.inputs.environment || 'dev') }}",
    );
    // A published APK must survive the next website deploy.
    const sync = workflow.slice(workflow.indexOf('--delete'));
    expect(sync.indexOf('--exclude "downloads/*"')).toBeGreaterThan(-1);
    expect(sync.indexOf('--exclude "downloads/*"')).toBeLessThan(sync.indexOf('--cache-control "public, max-age=0'));
  });

  test('the contact page promises no answer or answer time (the mailbox is not set up yet)', () => {
    for (const locale of locales) {
      const { contact } = copy(locale);
      expect(Object.keys(contact).sort()).toEqual(['eyebrow', 'heading', 'info', 'partnerships', 'subtitle', 'write']);
    }
    expect(JSON.stringify(copy('en').contact)).not.toMatch(/reply|get back to you|within/i);
  });
});
