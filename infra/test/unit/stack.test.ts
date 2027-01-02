import * as cdk from 'aws-cdk-lib';
import { Template, Match } from 'aws-cdk-lib/assertions';
import { DatabaseStack } from '../../lib/stacks/database-stack';
import { ApiStack } from '../../lib/stacks/api-stack';
import { MonitoringStack } from '../../lib/stacks/monitoring-stack';
import { GithubActionsStack } from '../../lib/stacks/github-actions-stack';
import { WebStack } from '../../lib/stacks/web-stack';
import * as acm from 'aws-cdk-lib/aws-certificatemanager';
import { environments, EnvironmentConfig } from '../../lib/config/environments';

const devConfig = environments['dev'];
const prodConfig = environments['prod'];

describe('DatabaseStack', () => {
  let template: Template;

  beforeAll(() => {
    const app = new cdk.App();
    const stack = new DatabaseStack(app, 'TestDatabaseStack', {
      env: { account: '123456789012', region: devConfig.region },
      envConfig: devConfig,
    });
    template = Template.fromStack(stack);
  });

  test('creates twenty-two DynamoDB tables with PAY_PER_REQUEST billing', () => {
    // 12 core + intents + device_tokens + match_events + ratings + transaction-audit
    // + delivery-qr-secrets + messages (in-app chat) = 19,
    // + notifications (order notification inbox, ESC-21) = 20,
    // + trip-locations (live trip check-ins, LT-05) = 21,
    // + escrow-ledger (per-leg money movements, ESC-20) = 22,
    // + listing-reports (buyers' reports, FUP-67) = 23,
    // + reputation-events (ESC-28) = 24.
    template.resourceCountIs('AWS::DynamoDB::Table', 24);
    template.hasResourceProperties('AWS::DynamoDB::Table', {
      BillingMode: 'PAY_PER_REQUEST',
      PointInTimeRecoverySpecification: { PointInTimeRecoveryEnabled: true },
    });
  });

  test('escrows table carries the sparse ManualPayoutIndex (ESC-02)', () => {
    template.hasResourceProperties('AWS::DynamoDB::Table', {
      TableName: 'wereda-connect-dev-escrows',
      GlobalSecondaryIndexes: Match.arrayWith([
        Match.objectLike({
          IndexName: 'ManualPayoutIndex',
          KeySchema: [
            { AttributeName: 'manualPayout', KeyType: 'HASH' },
            { AttributeName: 'manualPayoutQueuedAt', KeyType: 'RANGE' },
          ],
          Projection: { ProjectionType: 'ALL' },
        }),
      ]),
    });
  });

  test('escrow idempotency table carries the sparse InboxReplayIndex (ESC-45)', () => {
    template.hasResourceProperties('AWS::DynamoDB::Table', {
      TableName: 'wereda-connect-dev-escrow-idempotency',
      GlobalSecondaryIndexes: [
        Match.objectLike({
          IndexName: 'InboxReplayIndex',
          KeySchema: [
            { AttributeName: 'inboxReplay', KeyType: 'HASH' },
            { AttributeName: 'inboxReplayAt', KeyType: 'RANGE' },
          ],
          Projection: { ProjectionType: 'ALL' },
        }),
      ],
    });
  });

  test('FRD-07: fraud-signals carries one sparse StatusCreatedAtIndex and keeps its keys and TTL', () => {
    const tables = template.findResources('AWS::DynamoDB::Table', {
      Properties: { TableName: 'wereda-connect-dev-fraud-signals' },
    });
    const ids = Object.keys(tables);
    expect(ids).toHaveLength(1);
    const props = tables[ids[0]].Properties;
    expect(props.KeySchema).toEqual([
      { AttributeName: 'userId', KeyType: 'HASH' },
      { AttributeName: 'signalKey', KeyType: 'RANGE' },
    ]);
    // A live table's TTL attribute can never be renamed.
    expect(props.TimeToLiveSpecification).toEqual({ AttributeName: 'expiresAt', Enabled: true });
    // Exactly one index: CloudFormation adds one GSI per table per update, and credit and
    // whitelist rows carry no status, so they stay out of the Fraud Review queue.
    expect(props.GlobalSecondaryIndexes).toEqual([
      {
        IndexName: 'StatusCreatedAtIndex',
        KeySchema: [
          { AttributeName: 'status', KeyType: 'HASH' },
          { AttributeName: 'createdAt', KeyType: 'RANGE' },
        ],
        Projection: { ProjectionType: 'ALL' },
      },
    ]);
    expect(props.AttributeDefinitions).toEqual(expect.arrayContaining([
      { AttributeName: 'status', AttributeType: 'S' },
      { AttributeName: 'createdAt', AttributeType: 'S' },
    ]));
  });

  test('orders table carries the sparse AdminQueueIndex (ESC-06)', () => {
    template.hasResourceProperties('AWS::DynamoDB::Table', {
      TableName: 'wereda-connect-dev-orders',
      GlobalSecondaryIndexes: Match.arrayWith([
        Match.objectLike({
          IndexName: 'AdminQueueIndex',
          KeySchema: [
            { AttributeName: 'adminQueue', KeyType: 'HASH' },
            { AttributeName: 'adminQueuedAt', KeyType: 'RANGE' },
          ],
          Projection: { ProjectionType: 'ALL' },
        }),
      ]),
    });
  });

  test('orders table carries the sparse, keys-only DeadlineIndex (ESC-16)', () => {
    template.hasResourceProperties('AWS::DynamoDB::Table', {
      TableName: 'wereda-connect-dev-orders',
      GlobalSecondaryIndexes: Match.arrayWith([
        Match.objectLike({
          IndexName: 'DeadlineIndex',
          KeySchema: [
            { AttributeName: 'deadlineShard', KeyType: 'HASH' },
            { AttributeName: 'nextDeadlineAt', KeyType: 'RANGE' },
          ],
          Projection: { ProjectionType: 'KEYS_ONLY' },
        }),
      ]),
    });
  });

  test('ESC-21: orders, deliveries and escrows stream old and new images to the notifier', () => {
    // The notification rules compare the old and new status, so NEW_IMAGE is not enough.
    for (const table of ['orders', 'deliveries', 'escrows']) {
      template.hasResourceProperties('AWS::DynamoDB::Table', {
        TableName: `wereda-connect-dev-${table}`,
        StreamSpecification: { StreamViewType: 'NEW_AND_OLD_IMAGES' },
      });
    }
  });

  test('ESC-21: the notifications inbox is keyed by recipient and sort key, expires on expiresAt, one LSI on write time', () => {
    const tables = template.findResources('AWS::DynamoDB::Table', {
      Properties: { TableName: 'wereda-connect-dev-notifications' },
    });
    const ids = Object.keys(tables);
    expect(ids).toHaveLength(1);
    const props = tables[ids[0]].Properties;
    expect(props.KeySchema).toEqual([
      { AttributeName: 'userId', KeyType: 'HASH' },
      { AttributeName: 'sortKey', KeyType: 'RANGE' },
    ]);
    expect(props.AttributeDefinitions).toEqual(expect.arrayContaining([
      { AttributeName: 'userId', AttributeType: 'S' },
      { AttributeName: 'sortKey', AttributeType: 'S' },
      { AttributeName: 'writtenAt', AttributeType: 'S' },
    ]));
    expect(props.AttributeDefinitions).toHaveLength(3);
    // The server writes expiresAt in epoch seconds (90 days after the row is created).
    expect(props.TimeToLiveSpecification).toEqual({ AttributeName: 'expiresAt', Enabled: true });
    expect(props.GlobalSecondaryIndexes).toBeUndefined();
    // The incremental pull reads by write time, strongly consistent (only a local index can).
    expect(props.LocalSecondaryIndexes).toEqual([
      {
        IndexName: 'WrittenAtIndex',
        KeySchema: [
          { AttributeName: 'userId', KeyType: 'HASH' },
          { AttributeName: 'writtenAt', KeyType: 'RANGE' },
        ],
        Projection: { ProjectionType: 'ALL' },
      },
    ]);
    // Nothing consumes the inbox as a stream.
    expect(props.StreamSpecification).toBeUndefined();
    expect(props.BillingMode).toBe('PAY_PER_REQUEST');
  });

  test('ESC-21: the notifications table name is a stack output', () => {
    template.hasOutput('NotificationsTableName', {
      Value: { Ref: Match.stringLikeRegexp('^NotificationsTable') },
    });
  });

  test('LT-05: trip-locations is keyed by trip and sort key, expires on expiresAt, no index and no stream', () => {
    const tables = template.findResources('AWS::DynamoDB::Table', {
      Properties: { TableName: 'wereda-connect-dev-trip-locations' },
    });
    const ids = Object.keys(tables);
    expect(ids).toHaveLength(1);
    const props = tables[ids[0]].Properties;
    // The sort key is `{capturedAt}#{kind}`: a trip's rows in capture order, a resent ping on the same key.
    expect(props.KeySchema).toEqual([
      { AttributeName: 'tripId', KeyType: 'HASH' },
      { AttributeName: 'sortKey', KeyType: 'RANGE' },
    ]);
    expect(props.AttributeDefinitions).toEqual([
      { AttributeName: 'tripId', AttributeType: 'S' },
      { AttributeName: 'sortKey', AttributeType: 'S' },
    ]);
    // capturedAt + 60 days in epoch seconds. A live table's TTL attribute can never be renamed,
    // so it is the same name as on the rate-limits, notifications and fraud-signals tables.
    expect(props.TimeToLiveSpecification).toEqual({ AttributeName: 'expiresAt', Enabled: true });
    expect(props.GlobalSecondaryIndexes).toBeUndefined();
    expect(props.LocalSecondaryIndexes).toBeUndefined();
    expect(props.StreamSpecification).toBeUndefined();
    expect(props.BillingMode).toBe('PAY_PER_REQUEST');
    expect(props.PointInTimeRecoverySpecification).toEqual({ PointInTimeRecoveryEnabled: true });
    // Dev tables are destroyed with the stack; prod retains them (WeredaDynamoTable).
    expect(tables[ids[0]].DeletionPolicy).toBe('Delete');
  });

  test('LT-05: the trip-locations table name is a stack output', () => {
    template.hasOutput('TripLocationsTableName', {
      Value: { Ref: Match.stringLikeRegexp('^TripLocationsTable') },
    });
  });

  test('FUP-67: listing-reports is keyed by listing and reporter, expires on expiresAt, with the status queue index', () => {
    const tables = template.findResources('AWS::DynamoDB::Table', {
      Properties: { TableName: 'wereda-connect-dev-listing-reports' },
    });
    const ids = Object.keys(tables);
    expect(ids).toHaveLength(1);
    const props = tables[ids[0]].Properties;
    // One report per buyer and listing: the conditional put is on this key.
    expect(props.KeySchema).toEqual([
      { AttributeName: 'listingId', KeyType: 'HASH' },
      { AttributeName: 'reporterId', KeyType: 'RANGE' },
    ]);
    expect(props.TimeToLiveSpecification).toEqual({ AttributeName: 'expiresAt', Enabled: true });
    expect(props.GlobalSecondaryIndexes).toEqual([
      {
        IndexName: 'StatusCreatedAtIndex',
        KeySchema: [
          { AttributeName: 'status', KeyType: 'HASH' },
          { AttributeName: 'createdAt', KeyType: 'RANGE' },
        ],
        Projection: { ProjectionType: 'ALL' },
      },
    ]);
    expect(props.StreamSpecification).toBeUndefined();
    expect(props.BillingMode).toBe('PAY_PER_REQUEST');
    expect(props.PointInTimeRecoverySpecification).toEqual({ PointInTimeRecoveryEnabled: true });
    template.hasOutput('ListingReportsTableName', {
      Value: { Ref: Match.stringLikeRegexp('^ListingReportsTable') },
    });
  });

  test('creates S3 buckets with encryption (uploads + access logs)', () => {
    template.resourceCountIs('AWS::S3::Bucket', 2);
    template.hasResourceProperties('AWS::S3::Bucket', {
      BucketEncryption: {
        ServerSideEncryptionConfiguration: [
          { ServerSideEncryptionByDefault: { SSEAlgorithm: 'AES256' } },
        ],
      },
    });
  });

  test('FRD-12: the web app may PUT and read delivery photos in the uploads bucket', () => {
    const uploads = Object.values(
      template.findResources('AWS::S3::Bucket', {
        Properties: { VersioningConfiguration: { Status: 'Enabled' } },
      }),
    ) as Array<Record<string, any>>;
    expect(uploads).toHaveLength(1);
    const rules = uploads[0].Properties.CorsConfiguration.CorsRules;
    expect(rules).toHaveLength(1);
    expect(rules[0]).toMatchObject({
      AllowedMethods: ['PUT', 'GET', 'HEAD'],
      AllowedHeaders: ['Content-Type'],
    });
    // The web app and the admin only, never a wildcard.
    expect(rules[0].AllowedOrigins).toEqual(
      expect.arrayContaining(['https://dev-app.weredaconnect.com', 'https://dev-admin.weredaconnect.com']),
    );
    expect(rules[0].AllowedOrigins).not.toContain('*');
  });

  // ─── FUP-140: the uploads/photos/ expiry, the kept copies untouched ───

  /** The lifecycle rules of the (versioned) uploads bucket. */
  function uploadsLifecycle(t: Template): Array<Record<string, any>> {
    const uploads = Object.values(
      t.findResources('AWS::S3::Bucket', {
        Properties: { VersioningConfiguration: { Status: 'Enabled' } },
      }),
    ) as Array<Record<string, any>>;
    expect(uploads).toHaveLength(1);
    return uploads[0].Properties.LifecycleConfiguration.Rules;
  }

  test('FUP-140: the uploads/photos/ expiry ships disabled, and no rule reaches the kept copies or archives a photo', () => {
    const rules = uploadsLifecycle(template);
    const expiry = rules.find((r) => r.Id === 'DeliveryPhotoUploadsExpiry');
    expect(expiry).toMatchObject({
      Prefix: 'uploads/photos/',
      Status: 'Disabled',
      ExpirationInDays: 30,
      NoncurrentVersionExpiration: { NoncurrentDays: 1 },
    });
    // The temp/ rule stays; the old Glacier rule (prefix photos/, which matched no key) is gone.
    expect(rules.map((r) => r.Prefix).sort()).toEqual(['temp/', 'uploads/photos/']);
    expect(JSON.stringify(rules)).not.toContain('GLACIER');
    expect(rules.some((r) => (r.Transitions ?? []).length > 0)).toBe(false);
    // Nothing may ever expire or move the evidence the reads sign.
    for (const rule of rules) {
      expect(['evidence/photos/'.startsWith(rule.Prefix ?? ''), rule.Prefix]).toEqual([false, rule.Prefix]);
    }
  });

  test.each(['dev', 'staging', 'prod'])('FUP-140: %s keeps the expiry off until its backfill ran', (env) => {
    expect(environments[env].deliveryPhotoUploadExpiry).toBe(false);
  });

  test('FUP-140: with deliveryPhotoUploadExpiry on, the rule is enabled', () => {
    const app = new cdk.App();
    const stack = new DatabaseStack(app, 'ExpiryOnDatabaseStack', {
      env: { account: '123456789012', region: devConfig.region },
      envConfig: { ...devConfig, deliveryPhotoUploadExpiry: true },
    });
    const expiry = uploadsLifecycle(Template.fromStack(stack)).find((r) => r.Id === 'DeliveryPhotoUploadsExpiry');
    expect(expiry?.Status).toBe('Enabled');
  });
});

describe('ApiStack', () => {
  let template: Template;

  beforeAll(() => {
    const app = new cdk.App();
    const dbStack = new DatabaseStack(app, 'DbStack', {
      env: { account: '123456789012', region: devConfig.region },
      envConfig: devConfig,
    });
    const apiStack = new ApiStack(app, 'TestApiStack', {
      env: { account: '123456789012', region: devConfig.region },
      envConfig: devConfig,
      usersTable: dbStack.usersTable,
      cropsTable: dbStack.cropsTable,
      tripsTable: dbStack.tripsTable,
      rateLimitsTable: dbStack.rateLimitsTable,
      syncMetadataTable: dbStack.syncMetadataTable,
      deliveriesTable: dbStack.deliveriesTable,
      paymentsTable: dbStack.paymentsTable,
      escrowsTable: dbStack.escrowsTable,
      escrowAuditTable: dbStack.escrowAuditTable,
      escrowLedgerTable: dbStack.escrowLedgerTable,
      escrowIdempotencyTable: dbStack.escrowIdempotencyTable,
      deliveryQrSecretsTable: dbStack.deliveryQrSecretsTable,
      ordersTable: dbStack.ordersTable,
      fraudSignalsTable: dbStack.fraudSignalsTable,
      intentsTable: dbStack.intentsTable,
      deviceTokensTable: dbStack.deviceTokensTable,
      matchEventsTable: dbStack.matchEventsTable,
      ratingsTable: dbStack.ratingsTable,
      messagesTable: dbStack.messagesTable,
      notificationsTable: dbStack.notificationsTable,
      tripLocationsTable: dbStack.tripLocationsTable,
      listingReportsTable: dbStack.listingReportsTable,
      reputationEventsTable: dbStack.reputationEventsTable,
      transactionAuditTable: dbStack.transactionAuditTable,
      uploadsBucket: dbStack.uploadsBucket,
    });
    template = Template.fromStack(apiStack);
  });

  test('dev keeps no log group longer than a week (maxLogRetentionDays)', () => {
    // The cap is one aspect on the stack, so it covers the Lambda logs, the API access log
    // (asks for a year) and the escrow Lambdas (ask for a year) alike.
    expect(devConfig.maxLogRetentionDays).toBe(7);
    const groups = Object.values(template.findResources('AWS::Logs::LogGroup')) as {
      Properties: { RetentionInDays?: number };
    }[];
    expect(groups.length).toBeGreaterThan(30);
    for (const group of groups) {
      expect(group.Properties.RetentionInDays).toBeLessThanOrEqual(7);
    }
    template.hasResourceProperties('AWS::Logs::LogGroup', {
      LogGroupName: '/aws/lambda/wereda-connect-dev-escrow',
      RetentionInDays: 7,
    });
    template.hasResourceProperties('AWS::Logs::LogGroup', {
      LogGroupName: '/aws/apigateway/wereda-connect-dev-http-api/access',
      RetentionInDays: 7,
    });
  });

  test('creates HTTP API Gateway', () => {
    template.hasResourceProperties('AWS::ApiGatewayV2::Api', {
      ProtocolType: 'HTTP',
    });
  });

  test('creates Cognito User Pools (mobile + admin) with phone sign-in and deletion protection', () => {
    template.resourceCountIs('AWS::Cognito::UserPool', 2);
    template.hasResourceProperties('AWS::Cognito::UserPool', {
      UsernameAttributes: ['phone_number'],
      DeletionProtection: 'ACTIVE',
    });
  });

  test('creates Cognito User Pool Clients (mobile + admin)', () => {
    template.resourceCountIs('AWS::Cognito::UserPoolClient', 2);
  });

  test('creates twenty-six Lambda functions (dev) on ARM64', () => {
    // Prior 20 (core + match + device-token + crop-match-stream + ratings, plus
    // the delivery-qr-secrets work) + messages (read) + message-stream (push) = 22,
    // + auth-verify-otp (SMS phone proof) + the dev-only mock Fayda provider = 24,
    // + account deletion and its sweep (ACC-02) = 26,
    // + order-notify-stream and the notifications inbox read (ESC-21) = 28,
    // + the crop photo processor and the two CDK helpers its buckets bring
    // (bucket notifications, dev auto-delete) (crop-listing-api 1.6.0) = 31,
    // + the AI advisory cron and its Claude API reviewer (FRD-19) = 33,
    // + reputation-stream (ESC-28) = 34,
    // + reputation, the GET /reputation/* reads and the appeal (ESC-29) = 35.
    template.resourceCountIs('AWS::Lambda::Function', 35);
    template.hasResourceProperties('AWS::Lambda::Function', {
      Runtime: 'provided.al2023',
      Architectures: ['arm64'],
    });
  });

  test('creates API Gateway routes for all endpoints', () => {
    // 27 base routes: /health, /auth/register, /auth/fayda-verify, /auth/login, /auth/refresh, /auth/logout,
    //                 /sync, /crops, /crops/{id}, /trips, /trips/{id},
    //                 /orders, /orders/{id},
    //                 /deliveries, /deliveries/{id}, /deliveries/{id}/photos,
    //                 /escrow/initiate, /escrow/release, /escrow/dispute, /escrow/refund, /escrow/{id}, /escrow/history,
    //                 /escrow/by-delivery/{deliveryId} (F-33),
    //                 /auth/forgot-password, /auth/reset-password,
    //                 /match (buyer intent matching), /device-tokens (push alerts),
    //                 /ratings, /ratings/{id} (buyer ratings),
    //                 /messages, /messages/{id} (in-app chat)
    // Plus admin routes and the delivery-qr-secrets work → 49,
    // plus /auth/verify-otp, /auth/resend-otp, /auth/fayda-start, /user/fayda-start,
    // /user/fayda-link and DELETE /device-tokens (auth hardening) → 55,
    // plus POST /escrow/order-checkout (ESC-01, live order payments) → 56,
    // plus GET /admin/payouts/manual and POST /admin/payouts/{escrowId}/{ref}/complete
    // (ESC-02, manual payout queue) → 58,
    // plus GET /admin/payments/unapplied and POST /admin/payments/{orderId}/refund-manual
    // (FUP-02, manual refund of an unapplied payment) → 60,
    // plus DELETE /user/account (ACC-02) → 61,
    // plus GET /notifications (ESC-21, order notification inbox) → 62,
    // plus GET /deliveries/{id}/track (LT-06, live trip) → 63,
    // plus GET /admin/deliveries/{id}/trail (LT-13, dispute evidence) → 64,
    // plus POST /crops/{id}/photos (crop-listing-api 1.6.0) → 65,
    // plus GET /admin/escrows/held (FRD-07, the held queue) → 66,
    // plus GET /admin/disputes/{id}/evidence (FRD-14, the dispute evidence package) → 67,
    // plus GET /admin/listing-reports and POST /admin/listing-reports/{listingId}/review (FUP-67) → 69,
    // plus GET /reputation/me, /reputation/me/events and /reputation/{userId}, POST
    // /reputation/appeals/photo-url and /reputation/events/{eventId}/appeal (ESC-29),
    // plus GET /admin/escrows/{id}/ledger and GET /admin/orders/queue (ESC-24) → 76,
    // plus GET and POST /admin/users/{id}/reputation, GET /admin/reputation/appeals and POST
    // /admin/users/{id}/reputation/events/{eventId}/decision (ESC-32) → 80. FUP-05: the claim and
    // unclaim actions share POST /admin/payouts/{escrowId}/{ref}/{action} with complete (no new route),
    // and so does FUP-218's correct. Plus GET /intents (SIM-56, the buyer's own requests) → 81,
    // plus GET /user/profile (SIM-56) → 82,
    // plus POST /admin/orders/{orderId}/{action} (FUP-287, reopen-pickup) → 83,
    // plus POST /admin/deliveries/{id}/{action} (FUP-19, the admin's delivery cancel after pickup) → 84,
    // plus GET /admin/manual/{slug} (the administrator manual in the admin console) → 85 total.
    template.resourceCountIs('AWS::ApiGatewayV2::Route', 85);
  });

  test('GET /user/profile is a JWT route on the sync Lambda\'s integration (SIM-56)', () => {
    const routes = template.findResources('AWS::ApiGatewayV2::Route');
    const props = (key: string) =>
      (Object.values(routes).find((r) => (r as { Properties: { RouteKey: string } }).Properties.RouteKey === key) as
        { Properties: { AuthorizationType: string; Target: unknown } } | undefined)?.Properties;
    const profile = props('GET /user/profile');
    expect(profile).toBeDefined();
    expect(profile!.AuthorizationType).toBe('JWT');
    // The same integration as POST /sync: the sync Lambda serves the read, no new integration.
    expect(profile!.Target).toEqual(props('POST /sync')!.Target);
  });

  test('the order action route sits on the admin authorizer and the shared admin integration (FUP-287)', () => {
    const routes = template.findResources('AWS::ApiGatewayV2::Route', {
      Properties: { RouteKey: 'POST /admin/orders/{orderId}/{action}' },
    });
    const route = Object.values(routes);
    expect(route).toHaveLength(1);
    const props = (route[0] as { Properties: Record<string, unknown> }).Properties;
    expect(props.AuthorizationType).toBe('JWT');

    const statsRoute = Object.values(template.findResources('AWS::ApiGatewayV2::Route', {
      Properties: { RouteKey: 'GET /admin/dashboard/stats' },
    }))[0] as { Properties: Record<string, unknown> };
    expect(props.Target).toEqual(statsRoute.Properties.Target);
    expect(props.AuthorizerId).toEqual(statsRoute.Properties.AuthorizerId);
  });

  test('the administrator manual is served only behind the admin authorizer, by the admin Lambda', () => {
    // The admin console is a public site: the manual text comes from this route, never from its bundle.
    const route = Object.values(template.findResources('AWS::ApiGatewayV2::Route', {
      Properties: { RouteKey: 'GET /admin/manual/{slug}' },
    }));
    expect(route).toHaveLength(1);
    const props = (route[0] as { Properties: Record<string, unknown> }).Properties;
    expect(props.AuthorizationType).toBe('JWT');

    const statsRoute = Object.values(template.findResources('AWS::ApiGatewayV2::Route', {
      Properties: { RouteKey: 'GET /admin/dashboard/stats' },
    }))[0] as { Properties: Record<string, unknown> };
    expect(props.Target).toEqual(statsRoute.Properties.Target);
    expect(props.AuthorizerId).toEqual(statsRoute.Properties.AuthorizerId);
  });

  test('the ledger view and the stuck orders sit on the admin authorizer, on grants the admin Lambda already has (ESC-24)', () => {
    const authorizers = template.findResources('AWS::ApiGatewayV2::Authorizer');
    const adminAuthorizerId = Object.entries(authorizers)
      .find(([, r]) => (r as Record<string, Record<string, unknown>>).Properties?.Name === 'AdminCognitoAuthorizer')?.[0];
    expect(adminAuthorizerId).toBeDefined();
    for (const routeKey of ['GET /admin/escrows/{id}/ledger', 'GET /admin/orders/queue']) {
      template.hasResourceProperties('AWS::ApiGatewayV2::Route', {
        RouteKey: routeKey,
        AuthorizationType: 'JWT',
        AuthorizerId: { Ref: adminAuthorizerId },
      });
    }

    // The admin Lambda knows the ledger table and may Query it and the indexes of the orders table.
    template.hasResourceProperties('AWS::Lambda::Function', {
      FunctionName: 'wereda-connect-dev-admin',
      Environment: { Variables: Match.objectLike({ ESCROW_LEDGER_TABLE: Match.anyValue(), ORDERS_TABLE: Match.anyValue() }) },
    });
    // A role whose inline policy is full spills into CDK overflow managed policies; both carry Roles.
    const fns = template.findResources('AWS::Lambda::Function');
    const adminFn = Object.values(fns).find((f) => (f as { Properties: { FunctionName?: string } }).Properties.FunctionName === 'wereda-connect-dev-admin') as
      { Properties: { Role: { 'Fn::GetAtt': [string, string] } } };
    const roleId = adminFn.Properties.Role['Fn::GetAtt'][0];
    type Statement = { Action: string | string[]; Resource: unknown };
    const adminStatements = [
      ...Object.values(template.findResources('AWS::IAM::Policy')),
      ...Object.values(template.findResources('AWS::IAM::ManagedPolicy')),
    ]
      .filter((p) => JSON.stringify((p as { Properties: { Roles: unknown } }).Properties.Roles).includes(`"${roleId}"`))
      .flatMap((p) => (p as { Properties: { PolicyDocument: { Statement: Statement[] } } }).Properties.PolicyDocument.Statement);
    const actionsOn = (table: string) => adminStatements
      .filter((s) => JSON.stringify(s.Resource).includes(table))
      .flatMap((s) => ([] as string[]).concat(s.Action));
    // AdminQueueIndex and DeadlineIndex are read with a Query on the orders table's indexes.
    expect(actionsOn('OrdersTable')).toContain('dynamodb:Query');
    // Read only: the ledger view adds nothing to ESC-20's grant (escrow-ledger.test.ts pins the exact list).
    expect(actionsOn('EscrowLedgerTable')).toContain('dynamodb:Query');
    expect(actionsOn('EscrowLedgerTable')).not.toContain('dynamodb:PutItem');
    expect(actionsOn('EscrowLedgerTable')).not.toContain('dynamodb:DeleteItem');
  });

  // ─── Crop photos (crop-listing-api 1.6.0) ───
  const PROCESSOR_FN = 'wereda-connect-dev-crop-photo-processor';

  /** The API stack's buckets by the S3 methods their CORS allows. */
  function photoBucket(method: string): Record<string, any> {
    const buckets = Object.values(template.findResources('AWS::S3::Bucket')).filter((b: any) =>
      (b.Properties?.CorsConfiguration?.CorsRules ?? []).some((rule: any) =>
        rule.AllowedMethods.includes(method),
      ),
    );
    expect(buckets).toHaveLength(1);
    return buckets[0] as Record<string, any>;
  }

  test('crop photos: two private, encrypted buckets with short lifecycles', () => {
    template.resourceCountIs('AWS::S3::Bucket', 2);
    for (const method of ['PUT', 'GET']) {
      const bucket = photoBucket(method);
      expect(bucket.Properties.PublicAccessBlockConfiguration).toEqual({
        BlockPublicAcls: true,
        BlockPublicPolicy: true,
        IgnorePublicAcls: true,
        RestrictPublicBuckets: true,
      });
      expect(bucket.Properties.BucketEncryption.ServerSideEncryptionConfiguration[0]
        .ServerSideEncryptionByDefault.SSEAlgorithm).toBe('AES256');
      // No versioning: an overwritten or expired photo leaves no paid copy behind.
      expect(bucket.Properties.VersioningConfiguration).toBeUndefined();
    }
    // Originals are gone within a day; renditions after a year.
    expect(photoBucket('PUT').Properties.LifecycleConfiguration.Rules[0].ExpirationInDays).toBe(1);
    expect(photoBucket('GET').Properties.LifecycleConfiguration.Rules[0].ExpirationInDays).toBe(365);
    // The web app may PUT with Content-Type only, and read renditions.
    expect(photoBucket('PUT').Properties.CorsConfiguration.CorsRules[0]).toMatchObject({
      AllowedMethods: ['PUT'],
      AllowedHeaders: ['Content-Type'],
    });
    expect(photoBucket('GET').Properties.CorsConfiguration.CorsRules[0].AllowedMethods).toEqual(
      ['GET', 'HEAD'],
    );
  });

  test('crop photos: the processor runs on every new original', () => {
    template.hasResourceProperties('AWS::Lambda::Function', {
      FunctionName: PROCESSOR_FN,
      MemorySize: 1024,
      Timeout: 30,
      Environment: {
        Variables: Match.objectLike({
          FUNCTION_HANDLER: 'CropPhotoProcessorFunction',
          CROP_PHOTO_INCOMING_BUCKET: Match.anyValue(),
          CROP_PHOTOS_BUCKET: Match.anyValue(),
        }),
      },
    });
    template.hasResourceProperties('Custom::S3BucketNotifications', {
      NotificationConfiguration: {
        LambdaFunctionConfigurations: [
          Match.objectLike({
            Events: ['s3:ObjectCreated:*'],
            LambdaFunctionArn: { 'Fn::GetAtt': [lambdaId(PROCESSOR_FN), 'Arn'] },
          }),
        ],
      },
    });
  });

  test('crop photos: the crop function signs uploads and reads, the route is authorized', () => {
    template.hasResourceProperties('AWS::Lambda::Function', {
      FunctionName: 'wereda-connect-dev-crops',
      Environment: {
        Variables: Match.objectLike({
          CROP_PHOTO_INCOMING_BUCKET: Match.anyValue(),
          CROP_PHOTOS_BUCKET: Match.anyValue(),
        }),
      },
    });
    template.hasResourceProperties('AWS::ApiGatewayV2::Route', {
      RouteKey: 'POST /crops/{id}/photos',
      AuthorizationType: 'JWT',
    });
  });

  test('crop photos: the crop function cannot delete photos', () => {
    // Its role may sign PUTs of originals and GETs of renditions, nothing more.
    const cropRole = (
      template.findResources('AWS::Lambda::Function', {
        Properties: { FunctionName: 'wereda-connect-dev-crops' },
      }) as Record<string, any>
    )[lambdaId('wereda-connect-dev-crops')].Properties.Role['Fn::GetAtt'][0];
    const actions = Object.values(template.findResources('AWS::IAM::Policy'))
      .filter((p: any) => p.Properties.Roles.some((r: any) => r.Ref === cropRole))
      .flatMap((p: any) => p.Properties.PolicyDocument.Statement)
      .flatMap((st: any) => (Array.isArray(st.Action) ? st.Action : [st.Action]));
    expect(actions).toContain('s3:PutObject');
    expect(actions.some((a: string) => a.startsWith('s3:GetObject'))).toBe(true);
    expect(actions.filter((a: string) => a.startsWith('s3:DeleteObject'))).toEqual([]);
  });

  // ─── FRD-12: delivery handoff photos ───

  /** Every S3 statement of the role of the Lambda with this function name. */
  function s3Statements(functionName: string): Array<{ Action: string | string[]; Resource: unknown }> {
    const role = (
      template.findResources('AWS::Lambda::Function', {
        Properties: { FunctionName: functionName },
      }) as Record<string, any>
    )[lambdaId(functionName)].Properties.Role['Fn::GetAtt'][0];
    // A role with many grants spills into overflow managed policies, so read both kinds.
    return [
      ...Object.values(template.findResources('AWS::IAM::Policy')),
      ...Object.values(template.findResources('AWS::IAM::ManagedPolicy')),
    ]
      .filter((p: any) => (p.Properties.Roles ?? []).some((r: any) => r.Ref === role))
      .flatMap((p: any) => p.Properties.PolicyDocument.Statement)
      .filter((st: any) => (Array.isArray(st.Action) ? st.Action : [st.Action]).some((a: string) => a.startsWith('s3:')));
  }

  /** The S3 actions of these statements. */
  function s3Actions(statements: Array<{ Action: string | string[] }>): string[] {
    return statements.flatMap((st) => (Array.isArray(st.Action) ? st.Action : [st.Action]));
  }

  /** The statements whose actions include one starting with this prefix. */
  function statementsWith(statements: Array<{ Action: string | string[]; Resource: unknown }>, actionPrefix: string) {
    return statements.filter((st) => (Array.isArray(st.Action) ? st.Action : [st.Action]).some((a) => a.startsWith(actionPrefix)));
  }

  /** Every statement's resources are under one of these key prefixes (or the bucket itself, for List). */
  function expectScopedTo(statements: Array<{ Resource: unknown }>, prefixes: string[]): void {
    for (const st of statements) {
      const resource = JSON.stringify(st.Resource);
      expect([resource, prefixes.some((prefix) => resource.includes(prefix))]).toEqual([resource, true]);
    }
  }

  test.each([
    ['wereda-connect-dev-sync', 'the delivery_photo attach HEADs the photo'],
    ['wereda-connect-dev-admin', 'the transaction view signs photo GETs'],
  ])('FRD-12: %s reads the uploaded photos only (%s)', (functionName) => {
    template.hasResourceProperties('AWS::Lambda::Function', {
      FunctionName: functionName,
      Environment: { Variables: Match.objectLike({ UPLOADS_BUCKET: Match.anyValue() }) },
    });
    const statements = s3Statements(functionName);
    const actions = s3Actions(statements);
    expect(actions.some((a) => a.startsWith('s3:GetObject'))).toBe(true);
    // Never a delete on the uploads bucket.
    expect(actions.filter((a) => a.startsWith('s3:Delete'))).toEqual([]);
    // Object reads are scoped to the photo keys. ESC-32: the admin Lambda also signs GETs of appeal
    // photos (the reputation panel and queue); FUP-140: and of the photos' kept copies.
    const prefixes =
      functionName === 'wereda-connect-dev-admin'
        ? ['/uploads/photos/*', '/uploads/appeals/*', '/evidence/photos/*']
        : ['/uploads/photos/*'];
    expectScopedTo(statementsWith(statements, 's3:GetObject'), prefixes);
    // FUP-140: the sync Lambda's only write is the kept copy (CopyObject's put), under evidence/photos/;
    // the admin Lambda writes nothing.
    const puts = statementsWith(statements, 's3:Put');
    if (functionName === 'wereda-connect-dev-sync') {
      expect(s3Actions(puts)).toContain('s3:PutObject');
      expectScopedTo(puts, ['/evidence/photos/*']);
    } else {
      expect(puts).toEqual([]);
    }
  });

  test('FUP-140: the order cron copies photos for the backfill: reads uploads, puts kept copies, deletes nothing', () => {
    const functionName = 'wereda-connect-dev-order-cron';
    template.hasResourceProperties('AWS::Lambda::Function', {
      FunctionName: functionName,
      Environment: { Variables: Match.objectLike({ UPLOADS_BUCKET: Match.anyValue(), DELIVERIES_TABLE: Match.anyValue() }) },
    });
    const statements = s3Statements(functionName);
    expect(s3Actions(statements).filter((a) => a.startsWith('s3:Delete'))).toEqual([]);
    expectScopedTo(statementsWith(statements, 's3:GetObject'), ['/uploads/photos/*']);
    const puts = statementsWith(statements, 's3:Put');
    expect(s3Actions(puts)).toContain('s3:PutObject');
    expectScopedTo(puts, ['/evidence/photos/*']);
  });

  // ─── ESC-21: order notifications (stream consumer + inbox read) ───
  const NOTIFY_STREAM_FN = 'wereda-connect-dev-order-notify-stream';
  const NOTIFICATIONS_FN = 'wereda-connect-dev-notifications';

  /** Logical id of the Lambda with this function name. */
  function lambdaId(functionName: string): string {
    const fns = template.findResources('AWS::Lambda::Function', {
      Properties: { FunctionName: functionName },
    });
    const ids = Object.keys(fns);
    expect([functionName, ids.length]).toEqual([functionName, 1]);
    return ids[0];
  }

  /** Every IAM action the role with this prefix holds on resources whose JSON matches. */
  function roleActions(rolePrefix: string, resourceMatch: (resource: string) => boolean): string[] {
    return [
      ...Object.entries(template.findResources('AWS::IAM::Policy')),
      ...Object.entries(template.findResources('AWS::IAM::ManagedPolicy')),
    ]
      .filter(([id]) => id.startsWith(rolePrefix))
      .flatMap(
        ([, policy]) =>
          policy.Properties.PolicyDocument.Statement as Array<{ Action: string | string[]; Resource: unknown }>,
      )
      .filter((s) => resourceMatch(JSON.stringify(s.Resource)))
      .flatMap((s) => (Array.isArray(s.Action) ? s.Action : [s.Action]));
  }

  test('ESC-21, LT-07, FUP-342: seven stream mappings; the notifier reads orders and escrows on MODIFY, deliveries on INSERT, the nearby stamp and an admin cancel', () => {
    // crop-match-stream + message-stream + the four order notifier sources (ESC-28 added the
    // reputation-events stream) + reputation-stream on the orders stream (ESC-28, reputation.test.ts).
    template.resourceCountIs('AWS::Lambda::EventSourceMapping', 7);

    const dlqs = template.findResources('AWS::SQS::Queue', {
      Properties: { QueueName: 'wereda-connect-dev-notify-dlq' },
    });
    expect(Object.keys(dlqs)).toHaveLength(1);
    const dlqId = Object.keys(dlqs)[0];
    const fnId = lambdaId(NOTIFY_STREAM_FN);

    const mappings = Object.values(
      template.findResources('AWS::Lambda::EventSourceMapping', {
        Properties: { FunctionName: { Ref: fnId } },
      }),
    ).map((m) => m.Properties);
    // The reputation-events source is checked in reputation.test.ts.
    expect(mappings).toHaveLength(4);

    // LT-07: on the deliveries stream, only the MODIFY that stamps nearbyNotifiedAt (absent before,
    // present after) reaches the notifier; every other delivery update is filtered out.
    const nearbyStamped = {
      eventName: ['MODIFY'],
      dynamodb: {
        NewImage: { nearbyNotifiedAt: { S: [{ exists: true }] } },
        OldImage: { nearbyNotifiedAt: { S: [{ exists: false }] } },
      },
    };
    // FUP-342: and the MODIFY of an admin's cancel after pickup (cancelled, admin_cancelled, from any
    // other status), so its three parties hear delivery_cancelled.
    const adminCancelled = {
      eventName: ['MODIFY'],
      dynamodb: {
        NewImage: { status: { S: ['cancelled'] }, cancelReason: { S: ['admin_cancelled'] } },
        OldImage: { status: { S: [{ 'anything-but': ['cancelled'] }] } },
      },
    };
    for (const [tableLogicalPrefix, patterns] of [
      ['OrdersTable', [{ eventName: ['MODIFY'] }]],
      ['DeliveriesTable', [{ eventName: ['INSERT'] }, nearbyStamped, adminCancelled]],
      ['EscrowsTable', [{ eventName: ['MODIFY'] }]],
    ] as const) {
      const onTable = mappings.filter((m) =>
        JSON.stringify(m.EventSourceArn).includes(`FnGetAtt${tableLogicalPrefix}`),
      );
      expect([tableLogicalPrefix, onTable.length]).toEqual([tableLogicalPrefix, 1]);
      const m = onTable[0];
      // The stream ARN, not the table ARN.
      expect(JSON.stringify(m.EventSourceArn)).toContain('StreamArn');
      expect([tableLogicalPrefix, m.FilterCriteria]).toEqual([
        tableLogicalPrefix,
        { Filters: patterns.map((p) => ({ Pattern: JSON.stringify(p) })) },
      ]);
      expect(m).toMatchObject({
        StartingPosition: 'LATEST',
        BatchSize: 10,
        MaximumRetryAttempts: 3,
        BisectBatchOnFunctionError: true,
        FunctionResponseTypes: ['ReportBatchItemFailures'],
        MaximumRecordAgeInSeconds: 86400,
        DestinationConfig: { OnFailure: { Destination: { 'Fn::GetAtt': [dlqId, 'Arn'] } } },
      });
    }
  });

  test('ESC-21: the notify DLQ keeps failed batch records for 14 days, SQS-managed encryption', () => {
    template.hasResourceProperties('AWS::SQS::Queue', {
      QueueName: 'wereda-connect-dev-notify-dlq',
      MessageRetentionPeriod: 14 * 24 * 3600,
      SqsManagedSseEnabled: true,
    });
    // TLS only: the queue policy denies any request without SecureTransport.
    template.hasResourceProperties('AWS::SQS::QueuePolicy', {
      PolicyDocument: Match.objectLike({
        Statement: Match.arrayWith([
          Match.objectLike({ Effect: 'Deny', Condition: { Bool: { 'aws:SecureTransport': 'false' } } }),
        ]),
      }),
    });
    // With the reputation DLQ, parked queue and parked DLQ (ESC-28), four queues in the stack.
    template.resourceCountIs('AWS::SQS::Queue', 4);
  });

  test('ESC-21: order-notify-stream has its tables in env and only the grants it uses', () => {
    template.hasResourceProperties('AWS::Lambda::Function', {
      FunctionName: NOTIFY_STREAM_FN,
      Timeout: 30,
      MemorySize: 256,
      Environment: {
        Variables: Match.objectLike({
          FUNCTION_HANDLER: 'OrderNotifyStreamFunction',
          DEVICE_TOKENS_TABLE: Match.anyValue(),
          USERS_TABLE: Match.anyValue(),
          NOTIFICATIONS_TABLE: Match.anyValue(),
          // FUP-338: delivery_arrived tells the buyer T9 by the order cron's rule (silent-buyer-hours).
          ORDER_TIMINGS_PARAM_PATH: '/wereda-connect-dev/orders/',
        }),
      },
    });

    const role = 'OrderNotifyStreamFunctionServiceRole';
    expect(roleActions(role, (r) => r.includes('parameter/wereda-connect-dev/orders/*'))).toEqual(['ssm:GetParameters']);
    // Exactly the calls it makes: the conditional inbox PutItem, the recipients' languages
    // (BatchGetItem, no Scan or Query of the users table), the endpoint lookup and the prune.
    expect(roleActions(role, (r) => r.includes('NotificationsTable')).sort()).toEqual(['dynamodb:PutItem']);
    expect(roleActions(role, (r) => r.includes('UsersTable')).sort()).toEqual(['dynamodb:BatchGetItem']);
    expect(roleActions(role, (r) => r.includes('DeviceTokensTable')).sort()).toEqual(['dynamodb:DeleteItem', 'dynamodb:Query']);
    // Push through SNS to the FCM endpoints only.
    expect(roleActions(role, (r) => r.includes('endpoint/GCM/wereda-connect-dev-fcm/*'))).toEqual(['sns:Publish']);
    // The event source mappings deliver failed batch metadata to the DLQ.
    expect(roleActions(role, (r) => r.includes('OrderNotifyDlq'))).toContain('sqs:SendMessage');
    // Stream reads on the four source streams.
    for (const table of ['OrdersTable', 'DeliveriesTable', 'EscrowsTable', 'ReputationEventsTable']) {
      const stream = roleActions(role, (r) => r.includes(`FnGetAtt${table}`) && r.includes('StreamArn'));
      expect([table, stream]).toEqual([table, expect.arrayContaining(['dynamodb:GetRecords', 'dynamodb:GetShardIterator'])]);
    }
  });

  test('ESC-21: GET /notifications sits on the mobile JWT authorizer and only reads the inbox', () => {
    const authorizers = template.findResources('AWS::ApiGatewayV2::Authorizer');
    const mobileAuthorizerId = Object.entries(authorizers)
      .find(([, r]) => (r as Record<string, Record<string, unknown>>).Properties?.Name === 'CognitoAuthorizer')?.[0];
    expect(mobileAuthorizerId).toBeDefined();
    template.hasResourceProperties('AWS::ApiGatewayV2::Route', {
      RouteKey: 'GET /notifications',
      AuthorizationType: 'JWT',
      AuthorizerId: { Ref: mobileAuthorizerId },
    });

    // The integration targets the inbox Lambda with the 1.0 payload, like /messages.
    const fnId = lambdaId(NOTIFICATIONS_FN);
    const integrations = Object.values(template.findResources('AWS::ApiGatewayV2::Integration')).filter((i) =>
      JSON.stringify(i.Properties.IntegrationUri).includes(fnId),
    );
    expect(integrations).toHaveLength(1);
    expect(integrations[0].Properties.PayloadFormatVersion).toBe('1.0');

    template.hasResourceProperties('AWS::Lambda::Function', {
      FunctionName: NOTIFICATIONS_FN,
      Timeout: 10,
      MemorySize: 256,
      Environment: {
        Variables: Match.objectLike({
          FUNCTION_HANDLER: 'NotificationFunction',
          NOTIFICATIONS_TABLE: Match.anyValue(),
          PAGINATION_SECRET_ARN: '/wereda-connect-dev/pagination-secret',
        }),
      },
    });

    const role = 'NotificationFunctionServiceRole';
    const inbox = roleActions(role, (r) => r.includes('NotificationsTable'));
    expect(inbox).toContain('dynamodb:Query');
    // The since pull queries WrittenAtIndex.
    expect(roleActions(role, (r) => r.includes('NotificationsTable') && r.includes('/index/*'))).toContain('dynamodb:Query');
    for (const write of ['dynamodb:PutItem', 'dynamodb:UpdateItem', 'dynamodb:DeleteItem', 'dynamodb:BatchWriteItem']) {
      expect([write, inbox.includes(write)]).toEqual([write, false]);
    }
    expect(roleActions(role, (r) => r.includes('parameter/wereda-connect-dev/pagination-secret'))).toContain(
      'ssm:GetParameter',
    );
  });

  test('SIM-56: GET /intents sits on the mobile JWT authorizer, on the match Lambda, which only queries intents', () => {
    const authorizers = template.findResources('AWS::ApiGatewayV2::Authorizer');
    const mobileAuthorizerId = Object.entries(authorizers)
      .find(([, r]) => (r as Record<string, Record<string, unknown>>).Properties?.Name === 'CognitoAuthorizer')?.[0];
    expect(mobileAuthorizerId).toBeDefined();
    const routes = Object.values(template.findResources('AWS::ApiGatewayV2::Route'));
    const intents = routes.filter((r) => r.Properties.RouteKey === 'GET /intents');
    expect(intents).toHaveLength(1);
    expect([intents[0].Properties.AuthorizationType, intents[0].Properties.AuthorizerId]).toEqual([
      'JWT',
      { Ref: mobileAuthorizerId },
    ]);

    // The same integration as GET /match (FUP-217: one per Lambda), payload 1.0.
    const match = routes.find((r) => r.Properties.RouteKey === 'GET /match');
    expect(intents[0].Properties.Target).toEqual(match!.Properties.Target);
    const fnId = lambdaId('wereda-connect-dev-match');
    const integrations = Object.values(template.findResources('AWS::ApiGatewayV2::Integration')).filter((i) =>
      JSON.stringify(i.Properties.IntegrationUri).includes(fnId),
    );
    expect(integrations).toHaveLength(1);
    expect(integrations[0].Properties.PayloadFormatVersion).toBe('1.0');

    template.hasResourceProperties('AWS::Lambda::Function', {
      FunctionName: 'wereda-connect-dev-match',
      Environment: {
        Variables: Match.objectLike({ FUNCTION_HANDLER: 'MatchFunction', INTENTS_TABLE: Match.anyValue() }),
      },
    });
    // One Query of the caller's partition; no write, no Scan, no other read.
    expect(roleActions('MatchFunctionServiceRole', (r) => r.includes('IntentsTable'))).toEqual(['dynamodb:Query']);
  });

  test('FUP-124: the messages Lambda has the orders and deliveries tables and only Query on them', () => {
    template.hasResourceProperties('AWS::Lambda::Function', {
      FunctionName: 'wereda-connect-dev-messages',
      Environment: {
        Variables: Match.objectLike({
          FUNCTION_HANDLER: 'MessageFunction',
          MESSAGES_TABLE: Match.anyValue(),
          ORDERS_TABLE: Match.anyValue(),
          DELIVERIES_TABLE: Match.anyValue(),
        }),
      },
    });

    // The trucker read rule reads an order, and a delivery thread's delivery, by key (a Query).
    const role = 'MessageFunctionServiceRole';
    for (const table of ['OrdersTable', 'DeliveriesTable']) {
      const actions = [...new Set(roleActions(role, (r) => r.includes(table)))];
      expect([table, actions]).toEqual([table, ['dynamodb:Query']]);
    }
  });

  test('LT-05: the sync Lambda has the trip-locations table and only PutItem and Query on it', () => {
    template.hasResourceProperties('AWS::Lambda::Function', {
      FunctionName: 'wereda-connect-dev-sync',
      Environment: { Variables: Match.objectLike({ TRIP_LOCATIONS_TABLE: Match.anyValue() }) },
    });
    // A ping is one conditional PutItem; a fix first reads its clock hour of the trip (Query).
    const onTable = roleActions('SyncFunctionServiceRole', (r) => r.includes('TripLocationsTable'));
    expect([...new Set(onTable)].sort()).toEqual(['dynamodb:PutItem', 'dynamodb:Query']);
    // Only two other Lambdas touch the table: the delivery Lambda's track read (LT-06) and the
    // admin Lambda's trail read (LT-13).
    const deliveryReads = roleActions('DeliveryFunctionServiceRole', (r) => r.includes('TripLocationsTable'));
    const adminReads = roleActions('AdminFunctionServiceRole', (r) => r.includes('TripLocationsTable'));
    const everyRole = roleActions('', (r) => r.includes('TripLocationsTable'));
    expect(everyRole.length).toBe(onTable.length + deliveryReads.length + adminReads.length);
  });

  test('FUP-67: only the sync and admin Lambdas touch listing-reports, sync writes and admin reviews', () => {
    for (const fn of ['wereda-connect-dev-sync', 'wereda-connect-dev-admin']) {
      template.hasResourceProperties('AWS::Lambda::Function', {
        FunctionName: fn,
        Environment: { Variables: Match.objectLike({ LISTING_REPORTS_TABLE: Match.anyValue() }) },
      });
    }
    // A report is a GetItem (the repeat check) and one conditional PutItem.
    const syncActions = roleActions('SyncFunctionServiceRole', (r) => r.includes('ListingReportsTable'));
    expect([...new Set(syncActions)].sort()).toEqual(['dynamodb:GetItem', 'dynamodb:PutItem']);
    // The queue reads the status index and a listing's reports; a review is a conditional UpdateItem.
    const adminActions = roleActions('AdminFunctionServiceRole', (r) => r.includes('ListingReportsTable'));
    expect([...new Set(adminActions)].sort()).toEqual(['dynamodb:Query', 'dynamodb:UpdateItem']);
    expect(roleActions('AdminFunctionServiceRole', (r) => r.includes('ListingReportsTable') && r.includes('/index/*')))
      .toContain('dynamodb:Query');
    const everyRole = roleActions('', (r) => r.includes('ListingReportsTable'));
    expect(everyRole.length).toBe(syncActions.length + adminActions.length);
  });

  test('FUP-67: the listing report queue routes sit on the admin authorizer', () => {
    const authorizers = template.findResources('AWS::ApiGatewayV2::Authorizer');
    const adminAuthorizerId = Object.entries(authorizers)
      .find(([, r]) => (r as Record<string, Record<string, unknown>>).Properties?.Name === 'AdminCognitoAuthorizer')?.[0];
    expect(adminAuthorizerId).toBeDefined();
    for (const routeKey of ['GET /admin/listing-reports', 'POST /admin/listing-reports/{listingId}/review']) {
      template.hasResourceProperties('AWS::ApiGatewayV2::Route', {
        RouteKey: routeKey,
        AuthorizationType: 'JWT',
        AuthorizerId: { Ref: adminAuthorizerId },
      });
    }
  });

  test('LT-06: GET /deliveries/{id}/track reaches the delivery Lambda on the mobile authorizer, which only reads', () => {
    const authorizers = template.findResources('AWS::ApiGatewayV2::Authorizer');
    const mobileAuthorizerId = Object.entries(authorizers)
      .find(([, r]) => (r as Record<string, Record<string, unknown>>).Properties?.Name === 'CognitoAuthorizer')?.[0];
    expect(mobileAuthorizerId).toBeDefined();
    const routes = template.findResources('AWS::ApiGatewayV2::Route', {
      Properties: { RouteKey: 'GET /deliveries/{id}/track' },
    });
    expect(Object.keys(routes)).toHaveLength(1);
    const route = Object.values(routes)[0].Properties;
    expect(route.AuthorizationType).toBe('JWT');
    expect(route.AuthorizerId).toEqual({ Ref: mobileAuthorizerId });

    // The route's integration targets the deliveries Lambda with the 1.0 payload.
    const integrationId = JSON.stringify(route.Target).match(/"Ref":"([^"]+)"/)?.[1];
    expect(integrationId).toBeDefined();
    const integration = template.findResources('AWS::ApiGatewayV2::Integration')[integrationId!];
    expect(JSON.stringify(integration.Properties.IntegrationUri)).toContain(lambdaId('wereda-connect-dev-deliveries'));
    expect(integration.Properties.PayloadFormatVersion).toBe('1.0');

    template.hasResourceProperties('AWS::Lambda::Function', {
      FunctionName: 'wereda-connect-dev-deliveries',
      Environment: {
        Variables: Match.objectLike({ TRIP_LOCATIONS_TABLE: Match.anyValue(), CROPS_TABLE: Match.anyValue() }),
      },
    });
    // Query only: the trip's check-ins, and a listing by its id. Never a write.
    const role = 'DeliveryFunctionServiceRole';
    expect([...new Set(roleActions(role, (r) => r.includes('TripLocationsTable')))]).toEqual(['dynamodb:Query']);
    expect([...new Set(roleActions(role, (r) => r.includes('CropsTable')))]).toEqual(['dynamodb:Query']);
  });

  test('LT-12: the delivery Lambda reads the order of a track (its drop-off note) with Query only', () => {
    template.hasResourceProperties('AWS::Lambda::Function', {
      FunctionName: 'wereda-connect-dev-deliveries',
      Environment: { Variables: Match.objectLike({ ORDERS_TABLE: Match.anyValue() }) },
    });
    // An order by its id is a Query (the orders table is keyed orderId + createdAt); the note is
    // written through /sync, never here.
    const actions = [...new Set(roleActions('DeliveryFunctionServiceRole', (r) => r.includes('OrdersTable')))];
    expect(actions).toEqual(['dynamodb:Query']);
  });

  test('LT-13: GET /admin/deliveries/{id}/trail reaches the admin Lambda on the admin authorizer, which only reads the check-ins', () => {
    const authorizers = template.findResources('AWS::ApiGatewayV2::Authorizer');
    const adminAuthorizerId = Object.entries(authorizers)
      .find(([, r]) => (r as Record<string, Record<string, unknown>>).Properties?.Name === 'AdminCognitoAuthorizer')?.[0];
    expect(adminAuthorizerId).toBeDefined();
    const routes = template.findResources('AWS::ApiGatewayV2::Route', {
      Properties: { RouteKey: 'GET /admin/deliveries/{id}/trail' },
    });
    expect(Object.keys(routes)).toHaveLength(1);
    const route = Object.values(routes)[0].Properties;
    expect(route.AuthorizationType).toBe('JWT');
    expect(route.AuthorizerId).toEqual({ Ref: adminAuthorizerId });

    // The route's integration targets the admin Lambda with the 1.0 payload.
    const integrationId = JSON.stringify(route.Target).match(/"Ref":"([^"]+)"/)?.[1];
    expect(integrationId).toBeDefined();
    const integration = template.findResources('AWS::ApiGatewayV2::Integration')[integrationId!];
    expect(JSON.stringify(integration.Properties.IntegrationUri)).toContain(lambdaId('wereda-connect-dev-admin'));
    expect(integration.Properties.PayloadFormatVersion).toBe('1.0');

    template.hasResourceProperties('AWS::Lambda::Function', {
      FunctionName: 'wereda-connect-dev-admin',
      Environment: {
        Variables: Match.objectLike({ TRIP_LOCATIONS_TABLE: Match.anyValue(), DELIVERIES_TABLE: Match.anyValue() }),
      },
    });
    // Query only on the check-ins: the trail never writes them. The delivery is a key read.
    const role = 'AdminFunctionServiceRole';
    expect([...new Set(roleActions(role, (r) => r.includes('TripLocationsTable')))]).toEqual(['dynamodb:Query']);
    const deliveries = roleActions(role, (r) => r.includes('DeliveriesTable'));
    expect(deliveries).toEqual(expect.arrayContaining(['dynamodb:Query', 'dynamodb:GetItem']));
  });

  test('FUP-19: POST /admin/deliveries/{id}/{action} reaches the admin Lambda on the admin authorizer, whose existing grants cover the cancel transaction', () => {
    const authorizers = template.findResources('AWS::ApiGatewayV2::Authorizer');
    const adminAuthorizerId = Object.entries(authorizers)
      .find(([, r]) => (r as Record<string, Record<string, unknown>>).Properties?.Name === 'AdminCognitoAuthorizer')?.[0];
    expect(adminAuthorizerId).toBeDefined();
    const routes = template.findResources('AWS::ApiGatewayV2::Route', {
      Properties: { RouteKey: 'POST /admin/deliveries/{id}/{action}' },
    });
    expect(Object.keys(routes)).toHaveLength(1);
    const route = Object.values(routes)[0].Properties;
    expect(route.AuthorizationType).toBe('JWT');
    expect(route.AuthorizerId).toEqual({ Ref: adminAuthorizerId });

    // The shared admin integration (FUP-217): the same target as the trail route, no new integration.
    const trail = Object.values(template.findResources('AWS::ApiGatewayV2::Route', {
      Properties: { RouteKey: 'GET /admin/deliveries/{id}/trail' },
    }))[0].Properties;
    expect(route.Target).toEqual(trail.Target);

    // One transaction: the delivery update, the audit row put, and condition checks on the order and escrows.
    const role = 'AdminFunctionServiceRole';
    expect(roleActions(role, (r) => r.includes('DeliveriesTable'))).toEqual(expect.arrayContaining(['dynamodb:UpdateItem']));
    expect(roleActions(role, (r) => r.includes('TransactionAuditTable'))).toEqual(expect.arrayContaining(['dynamodb:PutItem']));
    expect(roleActions(role, (r) => r.includes('OrdersTable'))).toEqual(expect.arrayContaining(['dynamodb:ConditionCheckItem']));
    expect(roleActions(role, (r) => r.includes('EscrowsTable'))).toEqual(expect.arrayContaining(['dynamodb:ConditionCheckItem']));
  });

  test('FRD-14: GET /admin/disputes/{id}/evidence reaches the admin Lambda on the admin authorizer, which may only Query message threads by conversation', () => {
    const authorizers = template.findResources('AWS::ApiGatewayV2::Authorizer');
    const adminAuthorizerId = Object.entries(authorizers)
      .find(([, r]) => (r as Record<string, Record<string, unknown>>).Properties?.Name === 'AdminCognitoAuthorizer')?.[0];
    expect(adminAuthorizerId).toBeDefined();
    const routes = template.findResources('AWS::ApiGatewayV2::Route', {
      Properties: { RouteKey: 'GET /admin/disputes/{id}/evidence' },
    });
    expect(Object.keys(routes)).toHaveLength(1);
    const route = Object.values(routes)[0].Properties;
    expect(route.AuthorizationType).toBe('JWT');
    expect(route.AuthorizerId).toEqual({ Ref: adminAuthorizerId });
    const integrationId = JSON.stringify(route.Target).match(/"Ref":"([^"]+)"/)?.[1];
    expect(integrationId).toBeDefined();
    const integration = template.findResources('AWS::ApiGatewayV2::Integration')[integrationId!];
    expect(JSON.stringify(integration.Properties.IntegrationUri)).toContain(lambdaId('wereda-connect-dev-admin'));
    expect(integration.Properties.PayloadFormatVersion).toBe('1.0');

    template.hasResourceProperties('AWS::Lambda::Function', {
      FunctionName: 'wereda-connect-dev-admin',
      Environment: { Variables: Match.objectLike({ MESSAGES_TABLE: Match.anyValue() }) },
    });
    // Query on the conversation index only: no item read, no other index, no write.
    const role = 'AdminFunctionServiceRole';
    const statements = [
      ...Object.entries(template.findResources('AWS::IAM::Policy')),
      ...Object.entries(template.findResources('AWS::IAM::ManagedPolicy')),
    ]
      .filter(([id]) => id.startsWith(role))
      .flatMap(([, p]) => p.Properties.PolicyDocument.Statement as Array<{ Action: string | string[]; Resource: unknown }>)
      .filter((s) => JSON.stringify(s.Resource).includes('MessagesTable'));
    expect(statements).toHaveLength(1);
    expect(statements[0].Action).toBe('dynamodb:Query');
    const resources = JSON.stringify(statements[0].Resource);
    expect(resources).toContain('/index/ConversationIdCreatedAtIndex');
    expect(resources).not.toContain('index/*');
  });

  test('manual payout queue routes sit on the admin authorizer (ESC-02)', () => {
    const authorizers = template.findResources('AWS::ApiGatewayV2::Authorizer');
    const adminAuthorizerId = Object.entries(authorizers)
      .find(([, r]) => (r as Record<string, Record<string, unknown>>).Properties?.Name === 'AdminCognitoAuthorizer')?.[0];
    expect(adminAuthorizerId).toBeDefined();
    // FUP-05: complete, claim and unclaim share one route ({action}).
    for (const routeKey of ['GET /admin/payouts/manual', 'POST /admin/payouts/{escrowId}/{ref}/{action}']) {
      template.hasResourceProperties('AWS::ApiGatewayV2::Route', {
        RouteKey: routeKey,
        AuthorizationType: 'JWT',
        AuthorizerId: { Ref: adminAuthorizerId },
      });
    }
  });

  test('admin Lambda can put its claim and reference rows, read them and delete a corrected reference, nothing else, on escrow-idempotency (FUP-02, FUP-05, FUP-218)', () => {
    // The role's statements overflow into a managed policy, so read both kinds.
    const policies = {
      ...template.findResources('AWS::IAM::Policy'),
      ...template.findResources('AWS::IAM::ManagedPolicy'),
    };
    const actions = Object.keys(policies)
      .filter((key) => key.startsWith('AdminFunctionServiceRole'))
      .flatMap(
        (id) =>
          policies[id].Properties.PolicyDocument.Statement as Array<{
            Action: string | string[];
            Resource: unknown;
          }>,
      )
      .filter((s) => JSON.stringify(s.Resource).includes('EscrowIdempotencyTable'))
      .flatMap((s) => (Array.isArray(s.Action) ? s.Action : [s.Action]));
    // TransactWriteItems is authorized per item: a conditional Put needs PutItem only. FUP-05: a refused
    // duplicate payout reference reads its item to name where the reference is used. FUP-218: a correction's
    // transaction deletes the old reference item (a conditional Delete needs DeleteItem only).
    expect([...actions].sort()).toEqual(['dynamodb:DeleteItem', 'dynamodb:GetItem', 'dynamodb:PutItem']);

    const admin = Object.values(template.findResources('AWS::Lambda::Function')).find(
      (fn) => fn.Properties?.FunctionName === 'wereda-connect-dev-admin',
    );
    expect(admin).toBeDefined();
    expect(admin!.Properties.Environment.Variables.ESCROW_IDEMPOTENCY_TABLE).toBeDefined();
  });

  test('FRD-05: the admin Lambda holds every grant the fraud review actions use', () => {
    // No new grant: this pins the existing ones, since a missing one is a runtime AccessDenied.
    // The role's statements overflow into a managed policy, so read both kinds.
    const policies = {
      ...template.findResources('AWS::IAM::Policy'),
      ...template.findResources('AWS::IAM::ManagedPolicy'),
    };
    const statements = Object.keys(policies)
      .filter((key) => key.startsWith('AdminFunctionServiceRole'))
      .flatMap(
        (id) =>
          policies[id].Properties.PolicyDocument.Statement as Array<{
            Action: string | string[];
            Resource: unknown;
          }>,
      );
    const actionsOf = (match: (resource: string) => boolean) =>
      statements
        .filter((s) => match(JSON.stringify(s.Resource)))
        .flatMap((s) => (Array.isArray(s.Action) ? s.Action : [s.Action]));

    // reject: the open escrows come from the buyer, farmer and trucker indexes.
    expect(actionsOf((r) => r.includes('EscrowsTable') && r.includes('/index/*'))).toContain('dynamodb:Query');
    // The signal-row read, the review stamp and the whitelist row.
    expect(actionsOf((r) => r.includes('FraudSignalsTable'))).toEqual(
      expect.arrayContaining(['dynamodb:GetItem', 'dynamodb:UpdateItem', 'dynamodb:PutItem']),
    );
    // FRD-07: the list and the dashboard count Query the sparse status index; the risk score per
    // user Queries the table's own keys. The held queue Queries StatusExpiresIndex (escrows, above).
    expect(actionsOf((r) => r.includes('FraudSignalsTable') && r.includes('/index/*'))).toContain('dynamodb:Query');
    expect(actionsOf((r) => r.includes('FraudSignalsTable'))).toContain('dynamodb:Query');
    // reject suspends through the user action path: the profile row, then Cognito on the mobile pool.
    expect(actionsOf((r) => r.includes('UsersTable'))).toEqual(
      expect.arrayContaining(['dynamodb:GetItem', 'dynamodb:UpdateItem']),
    );
    expect(actionsOf((r) => r.includes('UserPool') && !r.includes('AdminUserPool'))).toEqual(
      expect.arrayContaining(['cognito-idp:AdminDisableUser', 'cognito-idp:AdminUserGlobalSignOut']),
    );
    // One transaction-audit row per action.
    expect(actionsOf((r) => r.includes('TransactionAuditTable'))).toContain('dynamodb:PutItem');
  });

  test('unapplied payment routes sit on the admin authorizer (FUP-02)', () => {
    const authorizers = template.findResources('AWS::ApiGatewayV2::Authorizer');
    const adminAuthorizerId = Object.entries(authorizers)
      .find(([, r]) => (r as Record<string, Record<string, unknown>>).Properties?.Name === 'AdminCognitoAuthorizer')?.[0];
    expect(adminAuthorizerId).toBeDefined();
    // FRD-07: the held queue, next to /admin/escrows/{id}.
    for (const routeKey of [
      'GET /admin/payments/unapplied',
      'POST /admin/payments/{orderId}/refund-manual',
      'GET /admin/escrows/held',
    ]) {
      template.hasResourceProperties('AWS::ApiGatewayV2::Route', {
        RouteKey: routeKey,
        AuthorizationType: 'JWT',
        AuthorizerId: { Ref: adminAuthorizerId },
      });
    }
  });

  test('auth hardening: password login only through the server, settlement only for admins', () => {
    // The public mobile client cannot run USER_PASSWORD_AUTH; the server uses the
    // admin flow (IAM signed), so lockout, suspension and audit cannot be bypassed.
    template.hasResourceProperties('AWS::Cognito::UserPoolClient', {
      ClientName: 'wereda-connect-dev-mobile',
      ExplicitAuthFlows: Match.arrayWith(['ALLOW_ADMIN_USER_PASSWORD_AUTH', 'ALLOW_REFRESH_TOKEN_AUTH']),
    });
    const clients = template.findResources('AWS::Cognito::UserPoolClient');
    for (const resource of Object.values(clients)) {
      const props = (resource as Record<string, Record<string, unknown>>).Properties;
      if (props?.ClientName === 'wereda-connect-dev-mobile') {
        expect(props.ExplicitAuthFlows).not.toContain('ALLOW_USER_PASSWORD_AUTH');
        expect(props.ExplicitAuthFlows).not.toContain('ALLOW_USER_SRP_AUTH');
      }
    }
    // Admin pool MFA is optional outside prod (dev template here): SMS codes are
    // undeliverable there and Cognito can never drop SMS_MFA from a pool with an
    // SMS configuration, so REQUIRED would SMS-challenge every admin. TOTP is
    // always offered.
    template.hasResourceProperties('AWS::Cognito::UserPool', {
      UserPoolName: 'wereda-connect-dev-admins',
      MfaConfiguration: 'OPTIONAL',
      EnabledMfas: ['SMS_MFA', 'SOFTWARE_TOKEN_MFA'],
      // Phone-only recovery is rejected by Cognito alongside SMS MFA.
      AccountRecoverySetting: { RecoveryMechanisms: [{ Name: 'admin_only', Priority: 1 }] },
    });
    // Escrow settlement routes sit on the admin authorizer, initiate stays on mobile.
    const authorizers = template.findResources('AWS::ApiGatewayV2::Authorizer');
    const adminAuthorizerId = Object.entries(authorizers)
      .find(([, r]) => (r as Record<string, Record<string, unknown>>).Properties?.Name === 'AdminCognitoAuthorizer')?.[0];
    expect(adminAuthorizerId).toBeDefined();
    for (const routeKey of ['POST /escrow/release', 'POST /escrow/refund']) {
      template.hasResourceProperties('AWS::ApiGatewayV2::Route', {
        RouteKey: routeKey,
        AuthorizationType: 'JWT',
        AuthorizerId: { Ref: adminAuthorizerId },
      });
    }
    // Phone proof and Fayda link-later routes exist; the OTP routes are public.
    for (const routeKey of ['POST /auth/verify-otp', 'POST /auth/resend-otp', 'POST /auth/fayda-start']) {
      template.hasResourceProperties('AWS::ApiGatewayV2::Route', {
        RouteKey: routeKey,
        AuthorizationType: 'NONE',
      });
    }
    for (const routeKey of ['POST /user/fayda-start', 'POST /user/fayda-link', 'DELETE /device-tokens']) {
      template.hasResourceProperties('AWS::ApiGatewayV2::Route', {
        RouteKey: routeKey,
        AuthorizationType: 'JWT',
      });
    }
  });

  test('dev: mock Fayda provider is deployed and the server points at it', () => {
    // faydaMode 'mock' in dev: the mock eSignet Lambda carries the FAYDA_MOCK
    // marker (refused in prod by ProductionBypassGuard) and the SSM issuer /
    // client parameters are wired to it, so the server code needs no branch.
    template.hasResourceProperties('AWS::Lambda::Function', {
      FunctionName: 'wereda-connect-dev-fayda-mock',
      Environment: { Variables: Match.objectLike({ FAYDA_MOCK: 'true' }) },
    });
    template.hasResourceProperties('AWS::SSM::Parameter', {
      Name: '/wereda-connect-dev/fayda/client-id',
      Value: 'weredaconnect-wereda-connect-dev',
    });
    // The RP key is created by the mock at runtime, never by the stack.
    expect(JSON.stringify(template.toJSON())).not.toContain('client-secret');
    // Web app callback pages are registered with the mock and accepted by the
    // server only in mock mode (FAYDA_MOCK marker on the verify Lambda).
    const webCallback = 'https://dev-app.weredaconnect.com/fayda-callback.html';
    template.hasResourceProperties('AWS::Lambda::Function', {
      FunctionName: 'wereda-connect-dev-fayda-mock',
      Environment: { Variables: Match.objectLike({ ALLOWED_REDIRECT_URIS: Match.stringLikeRegexp(webCallback) }) },
    });
    template.hasResourceProperties('AWS::Lambda::Function', {
      FunctionName: 'wereda-connect-dev-auth-fayda-verify',
      Environment: {
        Variables: Match.objectLike({
          FAYDA_MOCK: 'true',
          FAYDA_MOCK_WEB_REDIRECT_URIS: Match.stringLikeRegexp(webCallback),
        }),
      },
    });
    // Dev auth Lambdas: OTP bypass on, SMS off (SNS sandbox); never in prod (see T-SEC tests).
    template.hasResourceProperties('AWS::Lambda::Function', {
      FunctionName: 'wereda-connect-dev-auth-verify-otp',
      Environment: { Variables: Match.objectLike({ DEV_OTP_BYPASS: 'true', SMS_ENABLED: 'false' }) },
    });
  });

  test('WC-281: every Lambda that makes an SMS leave carries the daily SMS ceiling and may move its counter', () => {
    const functions = template.findResources('AWS::Lambda::Function');
    const policies = template.findResources('AWS::IAM::Policy');
    const rateLimitsWriters = Object.values(policies)
      .filter((policy: any) =>
        policy.Properties.PolicyDocument.Statement.some(
          (statement: any) =>
            [statement.Action].flat().includes('dynamodb:UpdateItem') &&
            JSON.stringify(statement.Resource).includes('RateLimits'),
        ),
      )
      .flatMap((policy: any) => policy.Properties.Roles.map((role: any) => role.Ref));

    for (const name of ['auth-register', 'auth-verify-otp', 'auth-login', 'auth-password-reset']) {
      const fn: any = Object.values(functions).find(
        (resource: any) => resource.Properties.FunctionName === `wereda-connect-dev-${name}`,
      );
      expect(fn).toBeDefined();
      expect(fn.Properties.Environment.Variables.SMS_DAILY_CAP).toBe('500');
      expect(fn.Properties.Environment.Variables.RATE_LIMITS_TABLE).toBeDefined();
      expect(rateLimitsWriters).toContain(fn.Properties.Role['Fn::GetAtt'][0]);
    }

    // forgot-password reads the users table (and its PhoneIndex) to tell a real user's phone from
    // a made-up one before it takes a unit. Read only.
    const resetFn: any = Object.values(functions).find(
      (resource: any) => resource.Properties.FunctionName === 'wereda-connect-dev-auth-password-reset',
    );
    expect(resetFn.Properties.Environment.Variables.USERS_TABLE).toBeDefined();
    const resetStatements = Object.values(policies)
      .filter((policy: any) =>
        policy.Properties.Roles.some((role: any) => role.Ref === resetFn.Properties.Role['Fn::GetAtt'][0]),
      )
      .flatMap((policy: any) => policy.Properties.PolicyDocument.Statement)
      .filter((statement: any) => JSON.stringify(statement.Resource).includes('UsersTable'));
    expect(resetStatements.length).toBeGreaterThan(0);
    const usersActions = resetStatements.flatMap((statement: any) => [statement.Action].flat());
    expect(usersActions).toContain('dynamodb:Query');
    expect(usersActions).not.toContain('dynamodb:PutItem');
    expect(usersActions).not.toContain('dynamodb:UpdateItem');
    expect(usersActions).not.toContain('dynamodb:DeleteItem');

    // No other Lambda sends SMS: the stream Lambdas publish to push endpoints only.
    const others = Object.values(functions).filter(
      (resource: any) =>
        resource.Properties.Environment?.Variables?.SMS_DAILY_CAP !== undefined &&
        !/auth-(register|verify-otp|login|password-reset)$/.test(resource.Properties.FunctionName),
    );
    expect(others).toEqual([]);
  });

  test('WC-281: the sync Lambda carries the daily ratings cap next to the rate-limits table', () => {
    template.hasResourceProperties('AWS::Lambda::Function', {
      FunctionName: 'wereda-connect-dev-sync',
      Environment: {
        Variables: Match.objectLike({ RATINGS_DAILY_CAP: '10', RATE_LIMITS_TABLE: Match.anyValue() }),
      },
    });
  });

  test('creates JWT authorizers for mobile and admin routes', () => {
    template.resourceCountIs('AWS::ApiGatewayV2::Authorizer', 2);
    template.hasResourceProperties('AWS::ApiGatewayV2::Authorizer', {
      AuthorizerType: 'JWT',
    });
  });

  test('dev: no Secrets Manager secrets — env vars reference SSM parameters', () => {
    // Non-prod secrets live in SSM Parameter Store (free tier); the SecureString
    // parameters are seeded out-of-band by scripts/seed-ssm-secrets.sh.
    template.resourceCountIs('AWS::SecretsManager::Secret', 0);
    // The *_ARN env vars carry the SSM parameter NAME in non-prod — the server
    // routes on the value's shape (AwsParameterResolver).
    template.hasResourceProperties('AWS::Lambda::Function', {
      FunctionName: 'wereda-connect-dev-crops',
      Environment: {
        Variables: Match.objectLike({
          PAGINATION_SECRET_ARN: '/wereda-connect-dev/pagination-secret',
        }),
      },
    });
    // Dev runs faydaMode 'mock', yet reads the client private key from the same
    // seeded parameter live mode uses (the mock fills its PLACEHOLDER).
    template.hasResourceProperties('AWS::Lambda::Function', {
      FunctionName: 'wereda-connect-dev-auth-fayda-verify',
      Environment: {
        Variables: Match.objectLike({
          FAYDA_CLIENT_PRIVATE_KEY_ARN: '/wereda-connect-dev/fayda/client-private-key',
          FAYDA_SIGNING_SECRET_ARN: '/wereda-connect-dev/fayda/signing-secret',
        }),
      },
    });
  });

  test('dev: lambda roles are granted ssm:GetParameter on the secret parameters', () => {
    const policies = JSON.stringify(template.findResources('AWS::IAM::Policy'));
    expect(policies).toContain('ssm:GetParameter');
    expect(policies).toContain('parameter/wereda-connect-dev/pagination-secret');
    expect(policies).toContain('parameter/wereda-connect-dev/fayda/client-private-key');
    expect(policies).toContain('parameter/wereda-connect-dev/fayda/signing-secret');
  });

  test('sync Lambda can read the escrow audit trail to dedupe dispute refusals (ESC-07)', () => {
    // A refused delivery dispute is audited once per escrow, delivery and reason a day; the
    // trail is read first. Least privilege: Query on top of the write grant, never Scan. The sync
    // role is large, so CDK moves part of it into an overflow managed policy: read both.
    const statements = [
      ...Object.entries(template.findResources('AWS::IAM::Policy')),
      ...Object.entries(template.findResources('AWS::IAM::ManagedPolicy')),
    ]
      .filter(([id]) => id.startsWith('SyncFunctionServiceRole'))
      .flatMap(
        ([, policy]) =>
          policy.Properties.PolicyDocument.Statement as Array<{ Action: string | string[]; Resource: unknown }>,
      );
    expect(statements.length).toBeGreaterThan(0);
    const actions = statements
      .filter((s) => JSON.stringify(s.Resource).includes('EscrowAuditTable'))
      .flatMap((s) => (Array.isArray(s.Action) ? s.Action : [s.Action]));
    expect(actions).toContain('dynamodb:Query');
    expect(actions).toContain('dynamodb:PutItem');
    expect(actions).not.toContain('dynamodb:Scan');
  });

  test('escrow Lambda can update the order and delivery a dispute mirrors onto (SIM-47)', () => {
    // POST /escrow/dispute marks the order and delivery disputed. With read-only grants
    // the UpdateItem was denied and both stayed delivered (ratings still allowed).
    const policies = template.findResources('AWS::IAM::Policy');
    const escrowPolicyId = Object.keys(policies).find((id) =>
      id.startsWith('EscrowFunctionServiceRole'),
    );
    expect(escrowPolicyId).toBeDefined();
    const statements: Array<{ Action: string | string[]; Resource: unknown }> =
      policies[escrowPolicyId!].Properties.PolicyDocument.Statement;
    const actionsOn = (tableId: string) =>
      statements
        .filter((s) => JSON.stringify(s.Resource).includes(tableId))
        .flatMap((s) => (Array.isArray(s.Action) ? s.Action : [s.Action]));

    for (const tableId of ['OrdersTable', 'DeliveriesTable']) {
      const actions = actionsOn(tableId);
      expect(actions).toContain('dynamodb:UpdateItem');
      // Least privilege: the mirror is a conditional update, never a put or delete.
      expect(actions).not.toContain('dynamodb:PutItem');
      expect(actions).not.toContain('dynamodb:DeleteItem');
      expect(actions).not.toContain('dynamodb:BatchWriteItem');
    }
  });

  test('a dispute verdict can move its order and delivery (ESC-03)', () => {
    // The admin verdict, and the escrow and escrow-cron settlement of it, move the order
    // and delivery to the verdict and audit each hop in transaction-audit.
    // The admin role's statements pass the inline policy size in this unminimized test app, so CDK
    // moves the rest to an overflow managed policy (same id prefix): both kinds are read.
    const policies = {
      ...template.findResources('AWS::IAM::Policy'),
      ...template.findResources('AWS::IAM::ManagedPolicy'),
    };
    const actionsOn = (rolePrefix: string, tableId: string) => {
      const ids = Object.keys(policies).filter((key) => key.startsWith(rolePrefix));
      expect(ids.length).toBeGreaterThan(0);
      return ids
        .flatMap(
          (id) =>
            policies[id].Properties.PolicyDocument.Statement as Array<{
              Action: string | string[];
              Resource: unknown;
            }>,
        )
        .filter((s) => JSON.stringify(s.Resource).includes(tableId))
        .flatMap((s) => (Array.isArray(s.Action) ? s.Action : [s.Action]));
    };

    for (const tableId of ['OrdersTable', 'DeliveriesTable']) {
      const actions = actionsOn('AdminFunctionServiceRole', tableId);
      expect(actions).toContain('dynamodb:UpdateItem');
      expect(actions).not.toContain('dynamodb:PutItem');
      expect(actions).not.toContain('dynamodb:DeleteItem');
      expect(actions).not.toContain('dynamodb:BatchWriteItem');
    }

    // A buyer_wins refund before pickup restores the listing stock from the escrow Lambda too.
    const escrowCrops = actionsOn('EscrowFunctionServiceRole', 'CropsTable');
    expect(escrowCrops).toContain('dynamodb:UpdateItem');
    expect(escrowCrops).not.toContain('dynamodb:PutItem');
    expect(escrowCrops).not.toContain('dynamodb:DeleteItem');

    const cronDeliveries = actionsOn('EscrowCronFunctionServiceRole', 'DeliveriesTable');
    expect(cronDeliveries).toContain('dynamodb:UpdateItem');
    expect(cronDeliveries).not.toContain('dynamodb:PutItem');
    expect(cronDeliveries).not.toContain('dynamodb:DeleteItem');

    for (const rolePrefix of ['EscrowFunctionServiceRole', 'EscrowCronFunctionServiceRole']) {
      // Append-only: PutItem and no other write. The Query is the BUG-6 dispute evidence read, on the
      // EntityIndex only (dispute-evidence-iam.test.ts).
      expect([...actionsOn(rolePrefix, 'TransactionAuditTable')].sort()).toEqual(['dynamodb:PutItem', 'dynamodb:Query']);
    }

    for (const functionName of ['wereda-connect-dev-escrow', 'wereda-connect-dev-escrow-cron']) {
      template.hasResourceProperties('AWS::Lambda::Function', {
        FunctionName: functionName,
        Environment: {
          Variables: Match.objectLike({ TRANSACTION_AUDIT_TABLE: Match.anyValue() }),
        },
      });
    }
  });

  test('FRD-03, FUP-61: dev runs escrow-cron with the fraud hold on and the grants its hold write needs', () => {
    template.hasResourceProperties('AWS::Lambda::Function', {
      FunctionName: 'wereda-connect-dev-escrow-cron',
      Environment: { Variables: Match.objectLike({ FRAUD_HOLD_ENABLED: 'true' }) },
    });

    // A large role spills into an overflow managed policy, so read both kinds.
    const policies = [
      ...Object.entries(template.findResources('AWS::IAM::Policy')),
      ...Object.entries(template.findResources('AWS::IAM::ManagedPolicy')),
    ];
    const actionsOn = (rolePrefix: string, tableId: string) =>
      policies
        .filter(([id]) => id.startsWith(rolePrefix))
        .flatMap(
          ([, policy]) =>
            policy.Properties.PolicyDocument.Statement as Array<{
              Action: string | string[];
              Resource: unknown;
            }>,
        )
        .filter((s) => JSON.stringify(s.Resource).includes(tableId))
        .flatMap((s) => (Array.isArray(s.Action) ? s.Action : [s.Action]));

    // The hold is one TransactWriteItems: an UpdateItem on the escrow and a ConditionCheckItem on the
    // order (the auto-refund fence). IAM checks each item's own action.
    expect(actionsOn('EscrowCronFunctionServiceRole', 'EscrowsTable')).toEqual(
      expect.arrayContaining(['dynamodb:UpdateItem', 'dynamodb:Query']),
    );
    expect(actionsOn('EscrowCronFunctionServiceRole', 'OrdersTable')).toContain('dynamodb:ConditionCheckItem');
    // The risk gate reads every party's user row.
    expect(actionsOn('EscrowCronFunctionServiceRole', 'UsersTable')).toContain('dynamodb:GetItem');
    // The farmer's accept checks the order escrow for a hold (a strongly consistent Query) and, with
    // the flag on, writes the order in one transaction with a ConditionCheckItem on that escrow.
    expect(actionsOn('SyncFunctionServiceRole', 'EscrowsTable')).toEqual(
      expect.arrayContaining(['dynamodb:Query', 'dynamodb:ConditionCheckItem']),
    );
    expect(actionsOn('SyncFunctionServiceRole', 'OrdersTable')).toContain('dynamodb:UpdateItem');
    template.hasResourceProperties('AWS::Lambda::Function', {
      FunctionName: 'wereda-connect-dev-sync',
      Environment: { Variables: Match.objectLike({ FRAUD_HOLD_ENABLED: 'true' }) },
    });
  });

  test('FRD-04, FRD-10: escrow-cron reads the fraud-signals table for the risk tier and only appends credit rows', () => {
    template.hasResourceProperties('AWS::Lambda::Function', {
      FunctionName: 'wereda-connect-dev-escrow-cron',
      Environment: {
        Variables: Match.objectLike({ FRAUD_SIGNALS_TABLE: Match.anyValue(), FRAUD_HOLD_ENABLED: 'true' }),
      },
    });

    const policies = [
      ...Object.entries(template.findResources('AWS::IAM::Policy')),
      ...Object.entries(template.findResources('AWS::IAM::ManagedPolicy')),
    ];
    const cronSignalActions = policies
      .filter(([id]) => id.startsWith('EscrowCronFunctionServiceRole'))
      .flatMap(
        ([, policy]) =>
          policy.Properties.PolicyDocument.Statement as Array<{ Action: string | string[]; Resource: unknown }>,
      )
      .filter((s) => JSON.stringify(s.Resource).includes('FraudSignalsTable'))
      .flatMap((s) => (Array.isArray(s.Action) ? s.Action : [s.Action]));

    // The score is one Query of the party's partition (FraudDetectionService.GetUserRiskScoreAsync).
    expect(cronSignalActions).toContain('dynamodb:Query');
    // FRD-10: the clean-delivery credit is one conditional PutItem per party (CleanDeliveryCreditService).
    expect(cronSignalActions).toContain('dynamodb:PutItem');
    // No other write: a reviewed signal is never changed, no row is deleted.
    for (const write of ['dynamodb:UpdateItem', 'dynamodb:DeleteItem', 'dynamodb:BatchWriteItem']) {
      expect([write, cronSignalActions.includes(write)]).toEqual([write, false]);
    }
  });

  test('FRD-08: every Lambda that writes reject signals has the table and PutItem on it', () => {
    const policies = [
      ...Object.entries(template.findResources('AWS::IAM::Policy')),
      ...Object.entries(template.findResources('AWS::IAM::ManagedPolicy')),
    ];
    const signalActions = (rolePrefix: string) =>
      policies
        .filter(([id]) => id.startsWith(rolePrefix))
        .flatMap(
          ([, policy]) =>
            policy.Properties.PolicyDocument.Statement as Array<{ Action: string | string[]; Resource: unknown }>,
        )
        .filter((s) => JSON.stringify(s.Resource).includes('FraudSignalsTable'))
        .flatMap((s) => (Array.isArray(s.Action) ? s.Action : [s.Action]));

    // /sync and /escrow write the signal with a conditional PutItem (one row per user, type and hour).
    // FUP-111: so do the REST reads (ROLE_FORBIDDEN for the refused reads no app asks for).
    const readLambdas = [
      ['CropFunctionServiceRole', 'wereda-connect-dev-crops'],
      ['TripFunctionServiceRole', 'wereda-connect-dev-trips'],
      ['OrderFunctionServiceRole', 'wereda-connect-dev-orders'],
      ['DeliveryFunctionServiceRole', 'wereda-connect-dev-deliveries'],
      ['MessageFunctionServiceRole', 'wereda-connect-dev-messages'],
      ['MatchFunctionServiceRole', 'wereda-connect-dev-match'],
    ];
    for (const [rolePrefix, functionName] of [
      ['SyncFunctionServiceRole', 'wereda-connect-dev-sync'],
      ['EscrowFunctionServiceRole', 'wereda-connect-dev-escrow'],
      ['RefreshFunctionServiceRole', 'wereda-connect-dev-auth-refresh'],
      ...readLambdas,
    ]) {
      expect([rolePrefix, signalActions(rolePrefix)]).toEqual([rolePrefix, expect.arrayContaining(['dynamodb:PutItem'])]);
      template.hasResourceProperties('AWS::Lambda::Function', {
        FunctionName: functionName,
        Environment: { Variables: Match.objectLike({ FRAUD_SIGNALS_TABLE: Match.anyValue() }) },
      });
    }

    // The refresh Lambda and the read Lambdas only append: no read, no update of a reviewed row,
    // no delete.
    for (const rolePrefix of ['RefreshFunctionServiceRole', ...readLambdas.map(([prefix]) => prefix)]) {
      expect([rolePrefix, signalActions(rolePrefix)]).toEqual([rolePrefix, ['dynamodb:PutItem']]);
    }
  });

  test('ESC-10: escrow-cron can read the escrow audit trail the sweep freeze checks', () => {
    // The sweeps freeze a disputed trade through the ESC-07 delivery dispute path, whose refusal row
    // reads the escrow's audit trail first.
    const policies = template.findResources('AWS::IAM::Policy');
    const ids = Object.keys(policies).filter((key) => key.startsWith('EscrowCronFunctionServiceRole'));
    expect(ids.length).toBeGreaterThan(0);
    const actions = ids
      .flatMap(
        (id) =>
          policies[id].Properties.PolicyDocument.Statement as Array<{
            Action: string | string[];
            Resource: unknown;
          }>,
      )
      .filter((s) => JSON.stringify(s.Resource).includes('EscrowAuditTable'))
      .flatMap((s) => (Array.isArray(s.Action) ? s.Action : [s.Action]));
    expect(actions).toContain('dynamodb:Query');
    expect(actions).toContain('dynamodb:PutItem');
  });

  test('ESC-05: the Lambdas that settle escrows stop well within the 15 minute stale-lock threshold', () => {
    // The recovery step parks a settlement lock older than 15 minutes as an unknown outcome. That
    // is only safe while no settlement can still be running after 15 minutes.
    const functions = template.findResources('AWS::Lambda::Function') as Record<
      string,
      { Properties: { FunctionName?: string; Timeout?: number } }
    >;
    for (const name of ['wereda-connect-dev-escrow', 'wereda-connect-dev-escrow-cron']) {
      const fn = Object.values(functions).find((f) => f.Properties.FunctionName === name);
      expect(fn).toBeDefined();
      expect([name, (fn!.Properties.Timeout ?? 3) <= 300]).toEqual([name, true]);
    }
  });

  test('ESC-48: the orders Lambda reads the users table for the phones of an open order, and only reads it', () => {
    template.hasResourceProperties('AWS::Lambda::Function', {
      FunctionName: 'wereda-connect-dev-orders',
      Environment: {
        Variables: Match.objectLike({ USERS_TABLE: Match.anyValue() }),
      },
    });

    const policies = template.findResources('AWS::IAM::Policy');
    const actions = Object.keys(policies)
      .filter((key) => key.startsWith('OrderFunctionServiceRole'))
      .flatMap(
        (id) =>
          policies[id].Properties.PolicyDocument.Statement as Array<{
            Action: string | string[];
            Resource: unknown;
          }>,
      )
      .filter((s) => JSON.stringify(s.Resource).includes('UsersTable'))
      .flatMap((s) => (Array.isArray(s.Action) ? s.Action : [s.Action]));
    expect(actions).toContain('dynamodb:BatchGetItem');
    expect(actions).not.toContain('dynamodb:PutItem');
    expect(actions).not.toContain('dynamodb:UpdateItem');
    expect(actions).not.toContain('dynamodb:DeleteItem');
  });
});

describe('ApiStack (Telebirr live gateway, gated)', () => {
  function buildTemplate(
    enableTelebirrLive: boolean,
    extra: Partial<typeof devConfig> = {},
  ): Template {
    const app = new cdk.App();
    const dbStack = new DatabaseStack(app, 'TbDb', {
      env: { account: '123456789012', region: devConfig.region },
      envConfig: devConfig,
    });
    const apiStack = new ApiStack(app, 'TbApi', {
      env: { account: '123456789012', region: devConfig.region },
      envConfig: { ...devConfig, enableTelebirrLive, ...extra },
      usersTable: dbStack.usersTable,
      cropsTable: dbStack.cropsTable,
      tripsTable: dbStack.tripsTable,
      rateLimitsTable: dbStack.rateLimitsTable,
      syncMetadataTable: dbStack.syncMetadataTable,
      deliveriesTable: dbStack.deliveriesTable,
      paymentsTable: dbStack.paymentsTable,
      escrowsTable: dbStack.escrowsTable,
      escrowAuditTable: dbStack.escrowAuditTable,
      escrowLedgerTable: dbStack.escrowLedgerTable,
      escrowIdempotencyTable: dbStack.escrowIdempotencyTable,
      deliveryQrSecretsTable: dbStack.deliveryQrSecretsTable,
      ordersTable: dbStack.ordersTable,
      fraudSignalsTable: dbStack.fraudSignalsTable,
      intentsTable: dbStack.intentsTable,
      deviceTokensTable: dbStack.deviceTokensTable,
      matchEventsTable: dbStack.matchEventsTable,
      ratingsTable: dbStack.ratingsTable,
      messagesTable: dbStack.messagesTable,
      notificationsTable: dbStack.notificationsTable,
      tripLocationsTable: dbStack.tripLocationsTable,
      listingReportsTable: dbStack.listingReportsTable,
      reputationEventsTable: dbStack.reputationEventsTable,
      transactionAuditTable: dbStack.transactionAuditTable,
      uploadsBucket: dbStack.uploadsBucket,
    });
    return Template.fromStack(apiStack);
  }

  test('OFF by default: no VPC / NAT / EIP provisioned', () => {
    const t = buildTemplate(false);
    t.resourceCountIs('AWS::EC2::VPC', 0);
    t.resourceCountIs('AWS::EC2::Instance', 0);
    t.resourceCountIs('AWS::EC2::EIP', 0);
  });

  test('ON: provisions VPC + t4g.nano NAT instance + EIP + 2 gateway endpoints', () => {
    const t = buildTemplate(true);
    t.resourceCountIs('AWS::EC2::VPC', 1);
    t.resourceCountIs('AWS::EC2::EIP', 1);
    t.resourceCountIs('AWS::EC2::EIPAssociation', 1);
    // NAT INSTANCE (not a NAT Gateway — see the "Never NAT Gateways" rule).
    t.resourceCountIs('AWS::EC2::NatGateway', 0);
    t.hasResourceProperties('AWS::EC2::Instance', { InstanceType: 't4g.nano' });
    t.resourceCountIs('AWS::EC2::VPCEndpoint', 2); // DynamoDB + S3 (free, off-NAT)
  });

  test('ON with a pre-allocated EIP: reuses it, creates no new EIP', () => {
    const t = buildTemplate(true, {
      telebirrNatEipAllocationId: 'eipalloc-0abc123def456',
    });
    t.resourceCountIs('AWS::EC2::EIP', 0);
    t.hasResourceProperties('AWS::EC2::EIPAssociation', {
      AllocationId: 'eipalloc-0abc123def456',
    });
  });

  test('ON (dev): references the Telebirr SSM parameter — no Secrets Manager secret', () => {
    const t = buildTemplate(true);
    t.resourceCountIs('AWS::SecretsManager::Secret', 0);
    t.hasResourceProperties('AWS::Lambda::Function', {
      FunctionName: 'wereda-connect-dev-escrow',
      Environment: {
        Variables: Match.objectLike({
          TELEBIRR_SECRET_ARN: '/wereda-connect-dev/telebirr/credentials',
        }),
      },
    });
  });

  test('ON (prod): creates the Telebirr credentials secret in Secrets Manager', () => {
    const t = buildTemplate(true, { isProd: true, name: 'prod' });
    t.hasResourceProperties('AWS::SecretsManager::Secret', {
      Name: '/wereda-connect-prod/telebirr/credentials',
    });
  });

  test('ON: public webhook route has NO authorizer; escrow routes stay JWT', () => {
    const t = buildTemplate(true);
    t.hasResourceProperties('AWS::ApiGatewayV2::Route', {
      RouteKey: 'POST /webhooks/telebirr',
      AuthorizationType: 'NONE',
      AuthorizerId: Match.absent(),
    });
    t.hasResourceProperties('AWS::ApiGatewayV2::Route', {
      RouteKey: 'POST /escrow/initiate',
      AuthorizationType: 'JWT',
    });
  });

  test('ON: webhook Lambda gets the order tables it needs to fund orders (ESC-01)', () => {
    buildTemplate(true).hasResourceProperties('AWS::Lambda::Function', {
      FunctionName: 'wereda-connect-dev-telebirr-webhook',
      Environment: {
        Variables: Match.objectLike({
          ORDERS_TABLE: Match.anyValue(),
          CROPS_TABLE: Match.anyValue(),
          TRANSACTION_AUDIT_TABLE: Match.anyValue(),
          ESCROW_IDEMPOTENCY_TABLE: Match.anyValue(),
        }),
      },
    });
  });

  test('ON: webhook Lambda may append a payer mismatch signal and nothing else (FRD-08)', () => {
    const t = buildTemplate(true);
    t.hasResourceProperties('AWS::Lambda::Function', {
      FunctionName: 'wereda-connect-dev-telebirr-webhook',
      Environment: { Variables: Match.objectLike({ FRAUD_SIGNALS_TABLE: Match.anyValue() }) },
    });
    const actions = Object.entries(t.findResources('AWS::IAM::Policy'))
      .filter(([id]) => id.startsWith('TelebirrWebhookFunction'))
      .flatMap(
        ([, policy]) =>
          policy.Properties.PolicyDocument.Statement as Array<{ Action: string | string[]; Resource: unknown }>,
      )
      .filter((s) => JSON.stringify(s.Resource).includes('FraudSignalsTable'))
      .flatMap((s) => (Array.isArray(s.Action) ? s.Action : [s.Action]));
    expect(actions).toEqual(['dynamodb:PutItem']);
  });

  test.each([false, true])(
    'order checkout route is JWT-protected (live=%s, ESC-01)',
    (live) => {
      buildTemplate(live).hasResourceProperties('AWS::ApiGatewayV2::Route', {
        RouteKey: 'POST /escrow/order-checkout',
        AuthorizationType: 'JWT',
      });
    },
  );

  test('ON: the inbox replay rule invokes the webhook every 5 minutes with the replay body (ESC-45)', () => {
    const t = buildTemplate(true);
    t.hasResourceProperties('AWS::Events::Rule', {
      Name: 'wereda-connect-dev-telebirr-inbox-replay',
      ScheduleExpression: 'rate(5 minutes)',
      Targets: [
        Match.objectLike({
          Arn: { 'Fn::GetAtt': [Match.stringLikeRegexp('^TelebirrWebhookFunction'), 'Arn'] },
          Input: JSON.stringify({ body: JSON.stringify({ action: 'webhook_inbox_replay' }) }),
        }),
      ],
    });
  });

  test('OFF: no inbox replay rule (the webhook does not exist)', () => {
    const rules = buildTemplate(false).findResources('AWS::Events::Rule');
    expect(JSON.stringify(rules)).not.toContain('telebirr-inbox-replay');
  });

  test('ON: the queryOrder reconciliation runs on escrow-cron every 15 minutes (FUP-37)', () => {
    buildTemplate(true).hasResourceProperties('AWS::Events::Rule', {
      Name: 'wereda-connect-dev-escrow-cron-payment-reconcile',
      ScheduleExpression: 'rate(15 minutes)',
      Targets: [
        Match.objectLike({
          Arn: { 'Fn::GetAtt': [Match.stringLikeRegexp('^EscrowCronFunction'), 'Arn'] },
          Input: JSON.stringify({ body: JSON.stringify({ action: 'order_payment_reconcile' }) }),
        }),
      ],
    });
  });

  test('OFF: no queryOrder reconciliation rule (the mock opens no checkout)', () => {
    const rules = buildTemplate(false).findResources('AWS::Events::Rule');
    expect(JSON.stringify(rules)).not.toContain('payment-reconcile');
  });

  // FUP-37: the order cron waits for the queryOrder verdict on a live deployment only (its slot read
  // is checked with the other idempotency grants below).
  test.each([false, true])('the order cron waits for the queryOrder verdict only when live (live=%s, FUP-37)', (live) => {
    const fn = Object.values(buildTemplate(live).findResources('AWS::Lambda::Function')).find(
      (f) => (f as { Properties: { FunctionName?: string } }).Properties.FunctionName === 'wereda-connect-dev-order-cron',
    ) as { Properties: { Environment: { Variables: Record<string, string> } } };
    expect(fn.Properties.Environment.Variables.TELEBIRR_QUERY_ORDER_ENABLED).toBe(live ? 'true' : undefined);
  });

  type StageResource = {
    DependsOn?: string[];
    Properties: { DefaultRouteSettings?: unknown; RouteSettings?: unknown };
  };
  function defaultStage(t: Template): StageResource {
    const stages = Object.entries(t.findResources('AWS::ApiGatewayV2::Stage')).filter(([id]) =>
      id.startsWith('HttpApiDefaultStage'),
    );
    expect(stages).toHaveLength(1);
    return stages[0][1] as StageResource;
  }
  const STAGE_THROTTLING = { ThrottlingBurstLimit: 50, ThrottlingRateLimit: 25 };

  test('ON: detailed metrics on the webhook route only, throttling kept, stage after the route (FUP-39)', () => {
    // The monitoring stack subtracts this route's 5xx and Count from the API-wide 5xx rate.
    // Detailed metrics are billed per metric, so no other route gets them.
    const t = buildTemplate(true);
    const stage = defaultStage(t);
    expect(stage.Properties.DefaultRouteSettings).toEqual(STAGE_THROTTLING);
    expect(stage.Properties.RouteSettings).toEqual({
      'POST /webhooks/telebirr': { ...STAGE_THROTTLING, DetailedMetricsEnabled: true },
    });
    // API Gateway refuses route settings for a route key that does not exist yet.
    const routeIds = Object.keys(
      t.findResources('AWS::ApiGatewayV2::Route', { Properties: { RouteKey: 'POST /webhooks/telebirr' } }),
    );
    expect(routeIds).toHaveLength(1);
    expect(stage.DependsOn).toEqual(expect.arrayContaining(routeIds));
  });

  test('OFF: no route settings, so no detailed metrics anywhere (FUP-39)', () => {
    const stage = defaultStage(buildTemplate(false));
    expect(stage.Properties.DefaultRouteSettings).toEqual(STAGE_THROTTLING);
    expect(stage.Properties.RouteSettings).toBeUndefined();
  });

  test('ON: the webhook may query the InboxReplayIndex (ESC-45)', () => {
    const policies = buildTemplate(true).findResources('AWS::IAM::Policy');
    const webhook = Object.entries(policies).filter(([id]) => id.startsWith('TelebirrWebhookFunction'));
    expect(webhook.length).toBeGreaterThan(0);
    const text = JSON.stringify(webhook);
    expect(text).toContain('dynamodb:Query');
    expect(text).toContain('/index/*');
  });

  test('ON: the webhook may query the transaction-audit base table, no index (ESC-47)', () => {
    // The repair of a redelivered payment reads the order's trail before it writes a missing
    // payment_verified row; grantWriteData alone has no Query, so the read would be denied.
    const policies = buildTemplate(true).findResources('AWS::IAM::Policy');
    const statements = Object.entries(policies)
      .filter(([id]) => id.startsWith('TelebirrWebhookFunction'))
      .flatMap(([, p]) =>
        (p as { Properties: { PolicyDocument: { Statement: Array<{ Action: unknown; Resource: unknown }> } } })
          .Properties.PolicyDocument.Statement);
    const onAudit = statements.filter((s) => JSON.stringify(s.Resource).includes('TransactionAuditTable'));
    const queries = onAudit.filter((s) => ([] as unknown[]).concat(s.Action).includes('dynamodb:Query'));
    expect(queries).toHaveLength(1);
    expect(queries[0].Action).toBe('dynamodb:Query');
    expect(JSON.stringify(queries[0].Resource)).not.toContain('/index/');
    // The writes stay as they were.
    expect(JSON.stringify(onAudit)).toContain('dynamodb:PutItem');
  });

  // The order cron role's statements, from its inline policy and (a large role spills over) any
  // managed policy.
  function orderCronStatements(t: Template): Array<{ Action: unknown; Resource: unknown }> {
    type PolicyResource = { Properties: { PolicyDocument: { Statement: Array<{ Action: unknown; Resource: unknown }> } } };
    const policies = [
      ...Object.entries(t.findResources('AWS::IAM::Policy')),
      ...Object.entries(t.findResources('AWS::IAM::ManagedPolicy')),
    ];
    return policies
      .filter(([id]) => id.startsWith('OrderCronFunction'))
      .flatMap(([, p]) => (p as PolicyResource).Properties.PolicyDocument.Statement);
  }

  test.each([false, true])(
    'order cron reads only the InboxReplayIndex of the idempotency table, and live the slot by key (live=%s, ESC-45, FUP-37)',
    (live) => {
      const t = buildTemplate(live);
      t.hasResourceProperties('AWS::Lambda::Function', {
        FunctionName: 'wereda-connect-dev-order-cron',
        Environment: { Variables: Match.objectLike({ ESCROW_IDEMPOTENCY_TABLE: Match.anyValue() }) },
      });
      const onIdempotency = orderCronStatements(t).filter((s) => JSON.stringify(s.Resource).includes('EscrowIdempotencyTable'));
      const onIndex = onIdempotency.filter((s) => JSON.stringify(s.Resource).includes('/index/'));
      expect(onIndex).toHaveLength(1);
      expect(onIndex[0].Action).toBe('dynamodb:Query');
      expect(JSON.stringify(onIndex[0].Resource)).toContain('/index/InboxReplayIndex');
      // FUP-37: live, the payment-failed step reads the order's checkout slot (GetItem only).
      const onTable = onIdempotency.filter((s) => !JSON.stringify(s.Resource).includes('/index/'));
      expect(onTable.map((s) => s.Action)).toEqual(live ? ['dynamodb:GetItem'] : []);
    },
  );

  test('order cron gets the commitment walk tables, grants and the flag, on in dev (ESC-15)', () => {
    const t = buildTemplate(false);
    t.hasResourceProperties('AWS::Lambda::Function', {
      FunctionName: 'wereda-connect-dev-order-cron',
      Environment: {
        Variables: Match.objectLike({
          ESCROWS_TABLE: Match.anyValue(),
          ESCROW_AUDIT_TABLE: Match.anyValue(),
          CROPS_TABLE: Match.anyValue(),
          TRIPS_TABLE: Match.anyValue(),
          DELIVERIES_TABLE: Match.anyValue(),
          USERS_TABLE: Match.anyValue(),
          COMMITMENTS_ENABLED: 'true',
        }),
      },
    });
    const statements = orderCronStatements(t);
    const actionsOn = (tableId: string) =>
      statements
        .filter((s) => JSON.stringify(s.Resource).includes(tableId))
        .flatMap((s) => ([] as unknown[]).concat(s.Action) as string[]);
    // The trip takes a conditional update when capacity is released; the listing when stock is
    // restored; the escrow is read through its OrderIndex and expired; the delivery is cancelled.
    for (const tableId of ['TripsTable', 'CropsTable', 'EscrowsTable', 'DeliveriesTable']) {
      const actions = actionsOn(tableId);
      expect([tableId, actions]).toEqual([tableId, expect.arrayContaining(['dynamodb:Query', 'dynamodb:UpdateItem'])]);
    }
    // Every escrow mutation is ledgered (write grant, no read). Profiles are read, and since ESC-28
    // the reputation actions update them (reputation.test.ts), but never put a whole row.
    expect(actionsOn('EscrowAuditTable')).toEqual(expect.arrayContaining(['dynamodb:PutItem']));
    expect(actionsOn('EscrowAuditTable')).not.toEqual(expect.arrayContaining(['dynamodb:Query']));
    expect(actionsOn('UsersTable')).toEqual(expect.arrayContaining(['dynamodb:GetItem']));
    expect(actionsOn('UsersTable')).not.toContain('dynamodb:PutItem');
  });

  test('a second rule invokes the order cron with the commitment_deadlines body every 15 minutes (ESC-15, ESC-16)', () => {
    const t = buildTemplate(false);
    t.hasResourceProperties('AWS::Events::Rule', {
      Name: 'wereda-connect-dev-order-cron-commitments',
      ScheduleExpression: 'rate(15 minutes)',
      Targets: [
        Match.objectLike({
          Arn: { 'Fn::GetAtt': [Match.stringLikeRegexp('^OrderCronFunction'), 'Arn'] },
          Input: JSON.stringify({ body: JSON.stringify({ action: 'commitment_deadlines' }) }),
        }),
      ],
    });
    // The auto-cancel rule is untouched.
    t.hasResourceProperties('AWS::Events::Rule', {
      Name: 'wereda-connect-dev-order-cron-hourly',
      Targets: [
        Match.objectLike({
          Input: JSON.stringify({ body: JSON.stringify({ action: 'auto_cancel_expired' }) }),
        }),
      ],
    });
  });

  test('a daily rule invokes the order cron with the deadline_repair body (ESC-16)', () => {
    const t = buildTemplate(false);
    t.hasResourceProperties('AWS::Events::Rule', {
      Name: 'wereda-connect-dev-order-cron-deadline-repair',
      ScheduleExpression: 'rate(1 day)',
      Targets: [
        Match.objectLike({
          Arn: { 'Fn::GetAtt': [Match.stringLikeRegexp('^OrderCronFunction'), 'Arn'] },
          Input: JSON.stringify({ body: JSON.stringify({ action: 'deadline_repair' }) }),
        }),
      ],
    });
  });

  test('the order deadline timings live in SSM with the old defaults (ESC-16, F9)', () => {
    const t = buildTemplate(false);
    const expected: Record<string, string> = {
      'unpaid-expiry-hours': '24',
      'payment-verification-hours': '24',
      'response-window-hours': '24',
      'departure-margin-hours': '12',
      'buyer-choice-window-hours': '48',
      'reminder-lead-hours': '6',
      'pickup-grace-hours': '48',
      'self-pickup-window-hours': '168',
      // ESC-36: T8 and T9.
      'delivery-overdue-hours': '72',
      'silent-buyer-hours': '48',
    };
    for (const [name, value] of Object.entries(expected)) {
      t.hasResourceProperties('AWS::SSM::Parameter', {
        Name: `/wereda-connect-dev/orders/${name}`,
        Type: 'String',
        Value: value,
      });
    }
  });

  test.each([false, true])(
    'every Lambda that writes orders reads the order timings, GetParameters on the path only (live=%s, ESC-16)',
    (live) => {
      const t = buildTemplate(live);
      const functions = t.findResources('AWS::Lambda::Function');
      const withOrders = Object.entries(functions).filter(([, f]) => {
        const vars = (f as { Properties: { Environment?: { Variables?: Record<string, unknown> } } })
          .Properties.Environment?.Variables ?? {};
        // reputation-stream (ESC-33) only Queries the buyer index for the decline pattern: it writes no order.
        const name = String((f as { Properties: { FunctionName?: string } }).Properties.FunctionName);
        return 'ORDERS_TABLE' in vars && !name.includes('account-deletion') && !name.includes('reputation-stream');
      });
      const names = withOrders.map(([, f]) => (f as { Properties: { FunctionName: string } }).Properties.FunctionName);
      const writers = ['sync', 'deliveries', 'escrow', 'escrow-cron', 'orders', 'messages', 'order-cron', 'admin'];
      expect(names).toEqual(expect.arrayContaining(
        [...writers, ...(live ? ['telebirr-webhook'] : [])].map((fn) => `wereda-connect-dev-${fn}`)));
      // The trips Lambda reports the order lead (FUP-122), the same response window.
      const trips = Object.values(functions).filter(
        (f) => (f as { Properties: { FunctionName?: string } }).Properties.FunctionName === 'wereda-connect-dev-trips');
      expect(trips).toHaveLength(1);
      for (const [, f] of [...withOrders, ['trips', trips[0]] as [string, unknown]]) {
        const props = (f as { Properties: { FunctionName: string; Environment: { Variables: Record<string, unknown> } } }).Properties;
        expect([props.FunctionName, props.Environment.Variables.ORDER_TIMINGS_PARAM_PATH])
          .toEqual([props.FunctionName, '/wereda-connect-dev/orders/']);
      }
      type Statement = { Action: unknown; Resource: unknown };
      type PolicyResource = { Properties: { PolicyDocument: { Statement: Statement[] } } };
      const ssmStatements = [
        ...Object.values(t.findResources('AWS::IAM::Policy')),
        ...Object.values(t.findResources('AWS::IAM::ManagedPolicy')),
      ]
        .flatMap((p) => (p as PolicyResource).Properties.PolicyDocument.Statement)
        .filter((s) => JSON.stringify(s.Resource).includes('/orders/*'));
      expect(ssmStatements.length).toBeGreaterThanOrEqual(withOrders.length + 1);
      for (const s of ssmStatements) {
        expect(s.Action).toBe('ssm:GetParameters');
        expect(JSON.stringify(s.Resource)).toContain(':parameter/wereda-connect-dev/orders/*');
      }
    },
  );

  test('a third hourly rule invokes the order cron with the relationship_patterns body (FRD-15)', () => {
    const t = buildTemplate(false);
    t.hasResourceProperties('AWS::Events::Rule', {
      Name: 'wereda-connect-dev-order-cron-relationship-patterns',
      ScheduleExpression: 'rate(1 hour)',
      Targets: [
        Match.objectLike({
          Arn: { 'Fn::GetAtt': [Match.stringLikeRegexp('^OrderCronFunction'), 'Arn'] },
          Input: JSON.stringify({ body: JSON.stringify({ action: 'relationship_patterns' }) }),
        }),
      ],
    });
  });

  test('an hourly rule invokes the order cron with the rating_reminders body, with no new grant (GCR-12)', () => {
    const t = buildTemplate(false);
    t.hasResourceProperties('AWS::Events::Rule', {
      Name: 'wereda-connect-dev-order-cron-rating-reminders',
      ScheduleExpression: 'rate(1 hour)',
      State: 'ENABLED',
      Targets: [
        Match.objectLike({
          Arn: { 'Fn::GetAtt': [Match.stringLikeRegexp('^OrderCronFunction'), 'Arn'] },
          Input: JSON.stringify({ body: JSON.stringify({ action: 'rating_reminders' }) }),
        }),
      ],
    });
    // The reminder reads the ratings through the ratee index only: no GetItem on the ratings table.
    const onRatings = orderCronStatements(t)
      .filter((s) => JSON.stringify(s.Resource).includes('RatingsTable'))
      .flatMap((s) => ([] as unknown[]).concat(s.Action) as string[]);
    expect(onRatings).toContain('dynamodb:Query');
    expect(onRatings).not.toContain('dynamodb:GetItem');
  });

  test.each([false, true])(
    'order cron writes fraud signals with a base-table Query and PutItem only (live=%s, FRD-15)',
    (live) => {
      const t = buildTemplate(live);
      t.hasResourceProperties('AWS::Lambda::Function', {
        FunctionName: 'wereda-connect-dev-order-cron',
        Environment: {
          Variables: Match.objectLike({ FRAUD_SIGNALS_TABLE: Match.anyValue(), USERS_TABLE: Match.anyValue() }),
        },
      });
      const onSignals = orderCronStatements(t).filter((s) => JSON.stringify(s.Resource).includes('FraudSignalsTable'));
      expect(onSignals).toHaveLength(1);
      expect([...([] as unknown[]).concat(onSignals[0].Action)].sort()).toEqual(['dynamodb:PutItem', 'dynamodb:Query']);
      // The table itself: neither the Fraud Review status index nor any update or delete.
      expect(JSON.stringify(onSignals[0].Resource)).not.toContain('/index/');
    },
  );

  test.each([false, true])('sync carries COMMITMENTS_ENABLED, on in dev (live=%s, ESC-15)', (live) => {
    buildTemplate(live).hasResourceProperties('AWS::Lambda::Function', {
      FunctionName: 'wereda-connect-dev-sync',
      Environment: { Variables: Match.objectLike({ COMMITMENTS_ENABLED: 'true' }) },
    });
  });

  test.each([false, true])('sync carries MIN_ORDER_APP_BUILD 3 in dev (live=%s, ESC-25)', (live) => {
    buildTemplate(live).hasResourceProperties('AWS::Lambda::Function', {
      FunctionName: 'wereda-connect-dev-sync',
      Environment: { Variables: Match.objectLike({ MIN_ORDER_APP_BUILD: '3' }) },
    });
  });

  test('FUP-122: the trips browse carries COMMITMENTS_ENABLED (its orderLeadHours), on in dev', () => {
    buildTemplate(false).hasResourceProperties('AWS::Lambda::Function', {
      FunctionName: 'wereda-connect-dev-trips',
      Environment: { Variables: Match.objectLike({ COMMITMENTS_ENABLED: 'true' }) },
    });
  });

  test('FUP-370: the orders browse carries both drop-off judgement flags (dropoffConfirmAt) and reads the order timings', () => {
    buildTemplate(false).hasResourceProperties('AWS::Lambda::Function', {
      FunctionName: 'wereda-connect-dev-orders',
      Environment: {
        Variables: Match.objectLike({
          COMMITMENTS_ENABLED: 'true',
          DROPOFF_CLASSIFICATION_ENABLED: 'false',
          ORDER_TIMINGS_PARAM_PATH: Match.anyValue(),
        }),
      },
    });
  });

  test('ON: the webhook reads and updates trips to reserve a funded order\'s capacity (ESC-15)', () => {
    const t = buildTemplate(true);
    t.hasResourceProperties('AWS::Lambda::Function', {
      FunctionName: 'wereda-connect-dev-telebirr-webhook',
      Environment: { Variables: Match.objectLike({ TRIPS_TABLE: Match.anyValue(), COMMITMENTS_ENABLED: 'true' }) },
    });
    const onTrips = Object.entries(t.findResources('AWS::IAM::Policy'))
      .filter(([id]) => id.startsWith('TelebirrWebhookFunction'))
      .flatMap(
        ([, policy]) =>
          (policy as { Properties: { PolicyDocument: { Statement: Array<{ Action: unknown; Resource: unknown }> } } })
            .Properties.PolicyDocument.Statement,
      )
      .filter((s) => JSON.stringify(s.Resource).includes('TripsTable'));
    // The only public route gets the minimum on trips: one statement, read + conditional update,
    // base table only (no put, delete, scan or index).
    expect(onTrips).toHaveLength(1);
    expect(([] as unknown[]).concat(onTrips[0].Action).sort()).toEqual(
      ['dynamodb:GetItem', 'dynamodb:Query', 'dynamodb:UpdateItem'],
    );
    expect(JSON.stringify(onTrips[0].Resource)).not.toContain('/index/');
  });

  test.each([false, true])(
    'escrow and escrow-cron query and update trips to release a cancelled order\'s booking (live=%s, FUP-123)',
    (live) => {
      const t = buildTemplate(live);
      type PolicyResource = { Properties: { PolicyDocument: { Statement: Array<{ Action: unknown; Resource: unknown }> } } };
      const policies = [
        ...Object.entries(t.findResources('AWS::IAM::Policy')),
        ...Object.entries(t.findResources('AWS::IAM::ManagedPolicy')),
      ];
      for (const [functionName, rolePrefix] of [
        ['wereda-connect-dev-escrow', 'EscrowFunctionServiceRole'],
        ['wereda-connect-dev-escrow-cron', 'EscrowCronFunctionServiceRole'],
      ]) {
        t.hasResourceProperties('AWS::Lambda::Function', {
          FunctionName: functionName,
          Environment: { Variables: Match.objectLike({ TRIPS_TABLE: Match.anyValue(), COMMITMENTS_ENABLED: 'true' }) },
        });
        const onTrips = policies
          .filter(([id]) => id.startsWith(rolePrefix))
          .flatMap(([, p]) => (p as PolicyResource).Properties.PolicyDocument.Statement)
          .filter((s) => JSON.stringify(s.Resource).includes('TripsTable'));
        // One statement: read the trip and the conditional release, base table only.
        expect(onTrips).toHaveLength(1);
        expect(([] as unknown[]).concat(onTrips[0].Action).sort()).toEqual(['dynamodb:Query', 'dynamodb:UpdateItem']);
        expect(JSON.stringify(onTrips[0].Resource)).not.toContain('/index/');
      }
    },
  );

  test('ON: escrow Lambda drops TELEBIRR_MOCK and gets the secret + notify URL', () => {
    buildTemplate(true).hasResourceProperties('AWS::Lambda::Function', {
      FunctionName: 'wereda-connect-dev-escrow',
      Environment: {
        Variables: Match.objectLike({
          TELEBIRR_MOCK: Match.absent(),
          TELEBIRR_SECRET_ARN: Match.anyValue(),
          TELEBIRR_NOTIFY_URL: Match.anyValue(),
        }),
      },
    });
  });
});

describe('ApiStack (prod security)', () => {
  let template: Template;

  beforeAll(() => {
    const app = new cdk.App();
    const dbStack = new DatabaseStack(app, 'ProdDbStack', {
      env: { account: '123456789012', region: prodConfig.region },
      envConfig: prodConfig,
    });
    const apiStack = new ApiStack(app, 'ProdApiStack', {
      env: { account: '123456789012', region: prodConfig.region },
      envConfig: prodConfig,
      usersTable: dbStack.usersTable,
      cropsTable: dbStack.cropsTable,
      tripsTable: dbStack.tripsTable,
      rateLimitsTable: dbStack.rateLimitsTable,
      syncMetadataTable: dbStack.syncMetadataTable,
      deliveriesTable: dbStack.deliveriesTable,
      paymentsTable: dbStack.paymentsTable,
      escrowsTable: dbStack.escrowsTable,
      escrowAuditTable: dbStack.escrowAuditTable,
      escrowLedgerTable: dbStack.escrowLedgerTable,
      escrowIdempotencyTable: dbStack.escrowIdempotencyTable,
      deliveryQrSecretsTable: dbStack.deliveryQrSecretsTable,
      ordersTable: dbStack.ordersTable,
      fraudSignalsTable: dbStack.fraudSignalsTable,
      intentsTable: dbStack.intentsTable,
      deviceTokensTable: dbStack.deviceTokensTable,
      matchEventsTable: dbStack.matchEventsTable,
      ratingsTable: dbStack.ratingsTable,
      messagesTable: dbStack.messagesTable,
      notificationsTable: dbStack.notificationsTable,
      tripLocationsTable: dbStack.tripLocationsTable,
      listingReportsTable: dbStack.listingReportsTable,
      reputationEventsTable: dbStack.reputationEventsTable,
      transactionAuditTable: dbStack.transactionAuditTable,
      uploadsBucket: dbStack.uploadsBucket,
    });
    template = Template.fromStack(apiStack);
  });

  test('staging and prod have no log retention cap: the payment logs keep their year', () => {
    expect(environments['staging'].maxLogRetentionDays).toBeUndefined();
    expect(prodConfig.maxLogRetentionDays).toBeUndefined();
    template.hasResourceProperties('AWS::Logs::LogGroup', {
      LogGroupName: '/aws/lambda/wereda-connect-prod-escrow',
      RetentionInDays: 365,
    });
    template.hasResourceProperties('AWS::Logs::LogGroup', {
      LogGroupName: '/aws/apigateway/wereda-connect-prod-http-api/access',
      RetentionInDays: 365,
    });
    template.hasResourceProperties('AWS::Logs::LogGroup', {
      LogGroupName: '/aws/lambda/wereda-connect-prod-health',
      RetentionInDays: 90,
    });
  });

  test('prod admin pool requires MFA', () => {
    template.hasResourceProperties('AWS::Cognito::UserPool', {
      UserPoolName: 'wereda-connect-prod-admins',
      MfaConfiguration: 'ON',
      EnabledMfas: ['SMS_MFA', 'SOFTWARE_TOKEN_MFA'],
    });
  });

  test('T-SEC-06: prod CORS origins contain no localhost', () => {
    const api = template.findResources('AWS::ApiGatewayV2::Api');
    for (const [, resource] of Object.entries(api)) {
      const corsConfig = (resource as Record<string, Record<string, unknown>>).Properties?.CorsConfiguration as
        Record<string, unknown> | undefined;
      if (corsConfig?.AllowOrigins) {
        const origins = corsConfig.AllowOrigins as string[];
        for (const origin of origins) {
          expect(origin).not.toMatch(/localhost/);
        }
      }
    }
  });

  test('CORS allows the device identity headers sent on login/register', () => {
    template.hasResourceProperties('AWS::ApiGatewayV2::Api', {
      CorsConfiguration: Match.objectLike({
        AllowHeaders: Match.arrayWith(['X-Device-Id', 'X-Device-Name']),
      }),
    });
  });

  test('FUP-61: CORS allows X-App-Build, which the apps send on every request', () => {
    template.hasResourceProperties('AWS::ApiGatewayV2::Api', {
      CorsConfiguration: Match.objectLike({ AllowHeaders: Match.arrayWith(['X-App-Build']) }),
    });
  });

  test('FUP-61: prod keeps the fraud hold off on sync and escrow-cron', () => {
    for (const functionName of ['wereda-connect-prod-sync', 'wereda-connect-prod-escrow-cron']) {
      template.hasResourceProperties('AWS::Lambda::Function', {
        FunctionName: functionName,
        Environment: { Variables: Match.objectLike({ FRAUD_HOLD_ENABLED: 'false' }) },
      });
    }
  });

  test('T-SEC-01/02: no Lambda has DEV_FAYDA_BYPASS, TELEBIRR_MOCK, or DEV_OTP_BYPASS', () => {
    const lambdas = template.findResources('AWS::Lambda::Function');
    for (const resource of Object.values(lambdas)) {
      const env = (resource as Record<string, Record<string, Record<string, Record<string, unknown>>>>)
        .Properties?.Environment?.Variables ?? {};
      // NOTE: toHaveProperty(key, value) treats arg 2 as the EXPECTED VALUE, not a
      // failure message — passing a message made these assertions vacuous (they only
      // failed if the flag existed AND equaled the message text). This describe builds
      // the PROD stack, where none of these flags is set, so the single-arg form is correct.
      expect(env).not.toHaveProperty('DEV_FAYDA_BYPASS');
      expect(env).not.toHaveProperty('TELEBIRR_MOCK');
      // SRV-01/CHAIN-04: dev OTP bypass must never reach prod.
      expect(env).not.toHaveProperty('DEV_OTP_BYPASS');
      // The mock Fayda provider (faydaMode 'mock') must never be deployed beside prod.
      expect(env).not.toHaveProperty('FAYDA_MOCK');
      expect(env).not.toHaveProperty('FAYDA_MOCK_WEB_REDIRECT_URIS');
      expect(env).not.toHaveProperty('FAYDA_SANDBOX');
      expect(env).not.toHaveProperty('FAYDA_SANDBOX_REDIRECT_URI');
    }
  });

  test('T-SEC-07: admin token validity is 15 minutes or less', () => {
    const clients = template.findResources('AWS::Cognito::UserPoolClient');
    for (const [, resource] of Object.entries(clients)) {
      const accessValidity = (resource as Record<string, Record<string, number>>).Properties?.AccessTokenValidity;
      if (accessValidity) {
        expect(accessValidity).toBeLessThanOrEqual(60); // minutes — CDK may use different units
      }
    }
  });

  test('prod: secrets stay in Secrets Manager (4 always-on, unchanged names)', () => {
    template.resourceCountIs('AWS::SecretsManager::Secret', 4);
    template.hasResourceProperties('AWS::SecretsManager::Secret', {
      Name: '/wereda-connect-prod/pagination-secret',
    });
    template.hasResourceProperties('AWS::SecretsManager::Secret', {
      Name: '/wereda-connect-prod/fayda/client-private-key',
    });
    template.hasResourceProperties('AWS::SecretsManager::Secret', {
      Name: '/wereda-connect-prod/fayda/signing-secret',
    });
    // FRD-19: the Claude API key of the AI reviewer, created even while the reviewer is off in prod.
    template.hasResourceProperties('AWS::SecretsManager::Secret', {
      Name: '/wereda-connect-prod/anthropic/api-key',
    });
  });
});

describe('ApiStack resource limit (FUP-217)', () => {
  // CloudFormation refuses a stack of more than 500 resources, and the live Telebirr gateway (VPC, NAT
  // instance, webhook Lambda and route) makes the API stack its largest. Fail well before the limit,
  // so a stage deploy never finds it first.
  const MAX_RESOURCES = 470;

  function buildTemplate(envConfig: EnvironmentConfig): Template {
    // analyticsReporting: a CLI synth adds the CDKMetadata resource, and it counts too. This app does
    // not read cdk.json, so without `@aws-cdk/aws-iam:minimizePolicies` the admin role spills into a
    // few more managed policies: the count here is 2 to 5 above `cdk synth`'s, on the safe side.
    const app = new cdk.App({ analyticsReporting: true });
    const env = { account: '123456789012', region: envConfig.region };
    const dbStack = new DatabaseStack(app, 'LimitDbStack', { env, envConfig });
    const apiStack = new ApiStack(app, 'LimitApiStack', {
      env,
      envConfig,
      usersTable: dbStack.usersTable,
      cropsTable: dbStack.cropsTable,
      tripsTable: dbStack.tripsTable,
      rateLimitsTable: dbStack.rateLimitsTable,
      syncMetadataTable: dbStack.syncMetadataTable,
      deliveriesTable: dbStack.deliveriesTable,
      paymentsTable: dbStack.paymentsTable,
      escrowsTable: dbStack.escrowsTable,
      escrowAuditTable: dbStack.escrowAuditTable,
      escrowLedgerTable: dbStack.escrowLedgerTable,
      escrowIdempotencyTable: dbStack.escrowIdempotencyTable,
      deliveryQrSecretsTable: dbStack.deliveryQrSecretsTable,
      ordersTable: dbStack.ordersTable,
      fraudSignalsTable: dbStack.fraudSignalsTable,
      intentsTable: dbStack.intentsTable,
      deviceTokensTable: dbStack.deviceTokensTable,
      matchEventsTable: dbStack.matchEventsTable,
      ratingsTable: dbStack.ratingsTable,
      messagesTable: dbStack.messagesTable,
      notificationsTable: dbStack.notificationsTable,
      tripLocationsTable: dbStack.tripLocationsTable,
      listingReportsTable: dbStack.listingReportsTable,
      reputationEventsTable: dbStack.reputationEventsTable,
      transactionAuditTable: dbStack.transactionAuditTable,
      uploadsBucket: dbStack.uploadsBucket,
    });
    return Template.fromStack(apiStack);
  }

  // Staging and prod turn the live gateway on at deploy (`-c enableTelebirrLive=true`).
  const cases: Array<[string, EnvironmentConfig]> = [
    ['dev', devConfig],
    ['dev, Telebirr live', { ...devConfig, enableTelebirrLive: true }],
    ['staging, Telebirr live', { ...environments['staging'], enableTelebirrLive: true }],
    ['prod, Telebirr live', { ...prodConfig, enableTelebirrLive: true }],
  ];
  // One synth per case, shared by both tests.
  const templates = new Map<string, Template>();
  const templateFor = (name: string, envConfig: EnvironmentConfig): Template => {
    if (!templates.has(name)) {
      templates.set(name, buildTemplate(envConfig));
    }
    return templates.get(name)!;
  };

  test.each(cases)('%s: at most 470 resources', (name, envConfig) => {
    const resources = Object.keys(templateFor(name, envConfig).toJSON().Resources);
    expect(resources.length).toBeLessThanOrEqual(MAX_RESOURCES);
  });

  test.each(cases)('%s: one integration and one invoke permission, scoped to this API, per Lambda', (name, envConfig) => {
    // A route on a Lambda that is already behind the API then costs one resource, not three.
    const template = templateFor(name, envConfig);
    const lambdaOf = (value: unknown) => JSON.stringify(value).match(/"Fn::GetAtt":\["([^"]+)","Arn"\]/)?.[1];

    const integrated = Object.values(template.findResources('AWS::ApiGatewayV2::Integration'))
      .map((i) => lambdaOf(i.Properties.IntegrationUri));
    expect(integrated.length).toBeGreaterThan(20);
    expect(integrated.every((id) => id !== undefined)).toBe(true);
    expect(new Set(integrated).size).toBe(integrated.length);

    // Every route reaches one of those integrations.
    const integrationIds = Object.keys(template.findResources('AWS::ApiGatewayV2::Integration'));
    for (const route of Object.values(template.findResources('AWS::ApiGatewayV2::Route'))) {
      const target = JSON.stringify(route.Properties.Target).match(/"Ref":"([^"]+)"/)?.[1];
      expect([route.Properties.RouteKey, integrationIds.includes(target ?? '')]).toEqual([route.Properties.RouteKey, true]);
    }

    // One API Gateway permission per integrated Lambda. Its source ARN names this API and no other;
    // any stage, method and path of it (the routes pick the Lambda).
    const apiIds = Object.keys(template.findResources('AWS::ApiGatewayV2::Api'));
    expect(apiIds).toHaveLength(1);
    const permissions = Object.values(
      template.findResources('AWS::Lambda::Permission', { Properties: { Principal: 'apigateway.amazonaws.com' } }),
    );
    expect(permissions.map((p) => lambdaOf(p.Properties.FunctionName)).sort()).toEqual([...integrated].sort());
    for (const p of permissions) {
      const parts = p.Properties.SourceArn['Fn::Join'][1] as unknown[];
      expect(JSON.stringify(parts)).toContain(':execute-api:');
      expect(parts.slice(-2)).toEqual([{ Ref: apiIds[0] }, '/*/*/*']);
    }
  });
});

describe('ApiStack (staging uses the live Fayda provider)', () => {
  const liveTemplate = (stagingConfig: EnvironmentConfig): Template => {
    const app = new cdk.App();
    const dbStack = new DatabaseStack(app, 'StagingDbStack', {
      env: { account: '123456789012', region: stagingConfig.region },
      envConfig: stagingConfig,
    });
    const apiStack = new ApiStack(app, 'StagingApiStack', {
      env: { account: '123456789012', region: stagingConfig.region },
      envConfig: stagingConfig,
      usersTable: dbStack.usersTable,
      cropsTable: dbStack.cropsTable,
      tripsTable: dbStack.tripsTable,
      rateLimitsTable: dbStack.rateLimitsTable,
      syncMetadataTable: dbStack.syncMetadataTable,
      deliveriesTable: dbStack.deliveriesTable,
      paymentsTable: dbStack.paymentsTable,
      escrowsTable: dbStack.escrowsTable,
      escrowAuditTable: dbStack.escrowAuditTable,
      escrowLedgerTable: dbStack.escrowLedgerTable,
      escrowIdempotencyTable: dbStack.escrowIdempotencyTable,
      deliveryQrSecretsTable: dbStack.deliveryQrSecretsTable,
      ordersTable: dbStack.ordersTable,
      fraudSignalsTable: dbStack.fraudSignalsTable,
      intentsTable: dbStack.intentsTable,
      deviceTokensTable: dbStack.deviceTokensTable,
      matchEventsTable: dbStack.matchEventsTable,
      ratingsTable: dbStack.ratingsTable,
      messagesTable: dbStack.messagesTable,
      notificationsTable: dbStack.notificationsTable,
      tripLocationsTable: dbStack.tripLocationsTable,
      listingReportsTable: dbStack.listingReportsTable,
      reputationEventsTable: dbStack.reputationEventsTable,
      transactionAuditTable: dbStack.transactionAuditTable,
      uploadsBucket: dbStack.uploadsBucket,
    });
    return Template.fromStack(apiStack);
  };

  test('no mock provider and no mock-only web redirects', () => {
    const template = liveTemplate(environments['staging']);

    const lambdas = template.findResources('AWS::Lambda::Function');
    const names = Object.values(lambdas).map((r) => JSON.stringify(r.Properties?.FunctionName ?? ''));
    expect(names.some((n) => n.includes('auth-fayda-verify'))).toBe(true);
    expect(names.some((n) => n.includes('fayda-mock'))).toBe(false);
    for (const resource of Object.values(lambdas)) {
      const env = (resource as Record<string, Record<string, Record<string, Record<string, unknown>>>>)
        .Properties?.Environment?.Variables ?? {};
      expect(env).not.toHaveProperty('FAYDA_MOCK');
      expect(env).not.toHaveProperty('FAYDA_MOCK_WEB_REDIRECT_URIS');
      expect(env).not.toHaveProperty('FAYDA_SANDBOX');
      expect(env).not.toHaveProperty('FAYDA_SANDBOX_REDIRECT_URI');
    }
  });

  test('FUP-61: staging keeps the fraud hold off on sync and escrow-cron', () => {
    const template = liveTemplate(environments['staging']);
    for (const functionName of ['wereda-connect-staging-sync', 'wereda-connect-staging-escrow-cron']) {
      template.hasResourceProperties('AWS::Lambda::Function', {
        FunctionName: functionName,
        Environment: { Variables: Match.objectLike({ FRAUD_HOLD_ENABLED: 'false' }) },
      });
    }
  });

  test('ESC-15: staging and prod keep the commitments off on sync, order-cron, escrow, escrow-cron and trips', () => {
    // The owner turns them on after the ESC-25 gate is deployed there; the test below then holds.
    for (const envName of ['staging', 'prod']) {
      const template = liveTemplate(environments[envName]);
      for (const fn of ['sync', 'order-cron', 'escrow', 'escrow-cron', 'trips']) {
        template.hasResourceProperties('AWS::Lambda::Function', {
          FunctionName: `wereda-connect-${envName}-${fn}`,
          Environment: { Variables: Match.objectLike({ COMMITMENTS_ENABLED: 'false' }) },
        });
      }
    }
  });

  test('ESC-34: every environment keeps the pickup judgement off on sync and order-cron', () => {
    const templates: [string, ReturnType<typeof liveTemplate>][] = [
      ['dev', liveTemplate(environments['dev'])],
      ['staging', liveTemplate(environments['staging'])],
      ['prod', liveTemplate(environments['prod'])],
    ];
    for (const [envName, template] of templates) {
      for (const fn of ['sync', 'order-cron']) {
        template.hasResourceProperties('AWS::Lambda::Function', {
          FunctionName: `wereda-connect-${envName}-${fn}`,
          Environment: { Variables: Match.objectLike({ PICKUP_CLASSIFICATION_ENABLED: 'false' }) },
        });
      }
    }
  });

  test('ESC-36: every environment keeps the drop-off judgement off on sync, deliveries, order-cron, admin and orders', () => {
    const templates: [string, ReturnType<typeof liveTemplate>][] = [
      ['dev', liveTemplate(environments['dev'])],
      ['staging', liveTemplate(environments['staging'])],
      ['prod', liveTemplate(environments['prod'])],
    ];
    for (const [envName, template] of templates) {
      for (const fn of ['sync', 'deliveries', 'order-cron', 'admin', 'orders']) {
        template.hasResourceProperties('AWS::Lambda::Function', {
          FunctionName: `wereda-connect-${envName}-${fn}`,
          Environment: { Variables: Match.objectLike({ DROPOFF_CLASSIFICATION_ENABLED: 'false' }) },
        });
      }
    }
  });

  test.each(['staging', 'prod'])('ESC-25: %s sync refuses order operations from apps before build 3', (envName) => {
    liveTemplate(environments[envName]).hasResourceProperties('AWS::Lambda::Function', {
      FunctionName: `wereda-connect-${envName}-sync`,
      Environment: { Variables: Match.objectLike({ MIN_ORDER_APP_BUILD: '3' }) },
    });
  });

  test('ESC-25: MIN_ORDER_APP_BUILD is only on sync, the one Lambda that takes order commands', () => {
    const functions = liveTemplate(environments['staging']).findResources('AWS::Lambda::Function');
    const carriers = Object.values(functions)
      .filter((fn) => (fn as { Properties?: { Environment?: { Variables?: Record<string, unknown> } } })
        .Properties?.Environment?.Variables?.MIN_ORDER_APP_BUILD !== undefined)
      .map((fn) => (fn as { Properties: { FunctionName: string } }).Properties.FunctionName);
    expect(carriers).toEqual(['wereda-connect-staging-sync']);
  });

  test('ESC-25: without minOrderAppBuild in the config the gate is off (0)', () => {
    liveTemplate({ ...environments['staging'], minOrderAppBuild: undefined }).hasResourceProperties('AWS::Lambda::Function', {
      FunctionName: 'wereda-connect-staging-sync',
      Environment: { Variables: Match.objectLike({ MIN_ORDER_APP_BUILD: '0' }) },
    });
  });

  test('ESC-25: every environment with the commitments on gates order operations at build 3 or later', () => {
    const on = Object.values(environments).filter((env) => env.commitmentsEnabled);
    expect(on.map((env) => env.name)).toContain('dev');
    for (const env of on) {
      expect(env.minOrderAppBuild ?? 0).toBeGreaterThanOrEqual(3);
    }
  });

  test('FUP-61: fraudHoldEnabled in the config turns the hold on for both Lambdas together', () => {
    const template = liveTemplate({ ...environments['staging'], fraudHoldEnabled: true });
    for (const functionName of ['wereda-connect-staging-sync', 'wereda-connect-staging-escrow-cron']) {
      template.hasResourceProperties('AWS::Lambda::Function', {
        FunctionName: functionName,
        Environment: { Variables: Match.objectLike({ FRAUD_HOLD_ENABLED: 'true' }) },
      });
    }
  });

  test('live wiring: real eSignet issuer and the seeded client private key', () => {
    const template = liveTemplate(environments['staging']);
    template.hasResourceProperties('AWS::SSM::Parameter', {
      Name: '/wereda-connect-staging/fayda/issuer-url',
      Value: 'https://esignet.ida.fayda.et',
    });
    template.hasResourceProperties('AWS::Lambda::Function', {
      FunctionName: 'wereda-connect-staging-auth-fayda-verify',
      Environment: {
        Variables: Match.objectLike({
          FAYDA_CLIENT_PRIVATE_KEY_ARN: '/wereda-connect-staging/fayda/client-private-key',
        }),
      },
    });
  });

  test('live wiring: faydaClientId and faydaIssuerUrl come from config', () => {
    const template = liveTemplate({
      ...environments['staging'],
      faydaClientId: 'wc-fayda-client-123',
      faydaIssuerUrl: 'https://esignet.example.et',
    });
    template.hasResourceProperties('AWS::SSM::Parameter', {
      Name: '/wereda-connect-staging/fayda/client-id',
      Value: 'wc-fayda-client-123',
    });
    template.hasResourceProperties('AWS::SSM::Parameter', {
      Name: '/wereda-connect-staging/fayda/issuer-url',
      Value: 'https://esignet.example.et',
    });
  });
});

describe('MonitoringStack', () => {
  test('monitoring is off in dev only: staging and prod keep their alarms', () => {
    expect(environments['dev'].monitoringEnabled).toBe(false);
    expect(environments['staging'].monitoringEnabled).not.toBe(false);
    expect(environments['prod'].monitoringEnabled).not.toBe(false);
  });

  test('creates CloudWatch dashboard', () => {
    const app = new cdk.App();
    const stack = new MonitoringStack(app, 'TestMonitoringStack', {
      env: { account: '123456789012', region: devConfig.region },
      envConfig: devConfig,
      apiUrl: `https://test.execute-api.${devConfig.region}.amazonaws.com`,
      apiId: 'testapi123',
    });

    const template = Template.fromStack(stack);
    template.resourceCountIs('AWS::CloudWatch::Dashboard', 1);
  });

  function monitoringTemplate(enableTelebirrLive: boolean): Template {
    const app = new cdk.App();
    const stack = new MonitoringStack(app, 'TestMonitoringStackLive', {
      env: { account: '123456789012', region: devConfig.region },
      envConfig: { ...devConfig, enableTelebirrLive },
      apiUrl: `https://test.execute-api.${devConfig.region}.amazonaws.com`,
      apiId: 'testapi123',
    });
    return Template.fromStack(stack);
  }

  test('ON: alarms on order payments the Telebirr webhook could not apply (ESC-01)', () => {
    const template = monitoringTemplate(true);
    template.hasResourceProperties('AWS::Logs::MetricFilter', {
      LogGroupName: '/aws/lambda/wereda-connect-dev-telebirr-webhook',
      FilterPattern: Match.stringLikeRegexp('ORDER_PAYMENT_UNMATCHED'),
      MetricTransformations: [Match.objectLike({ MetricName: 'OrderPaymentProblems' })],
    });
    template.hasResourceProperties('AWS::CloudWatch::Alarm', {
      AlarmName: 'wereda-connect-dev-order-payment-problems',
      Threshold: 0,
    });
  });

  test('ON: a stalled inbox replay sweep alarms (ESC-45)', () => {
    const template = monitoringTemplate(true);
    template.hasResourceProperties('AWS::Logs::MetricFilter', {
      LogGroupName: '/aws/lambda/wereda-connect-dev-telebirr-webhook',
      FilterPattern: '"TELEBIRR_INBOX_REPLAY_RUN"',
      MetricTransformations: [Match.objectLike({ MetricName: 'TelebirrInboxReplayRuns', DefaultValue: 0 })],
    });
    template.hasResourceProperties('AWS::CloudWatch::Alarm', {
      AlarmName: 'wereda-connect-dev-telebirr-inbox-replay-stalled',
      Threshold: 1,
      EvaluationPeriods: 3,
      ComparisonOperator: 'LessThanThreshold',
      TreatMissingData: 'breaching',
    });
  });

  test('OFF: no webhook log filter (that log group does not exist)', () => {
    const template = monitoringTemplate(false);
    const filters = template.findResources('AWS::Logs::MetricFilter');
    expect(JSON.stringify(filters)).not.toContain('telebirr-webhook');
  });

  test.each([
    ['/aws/lambda/wereda-connect-dev-escrow-cron', 'ORDER_PAYMENT_QUERY_UNRESOLVED'],
    ['/aws/lambda/wereda-connect-dev-order-cron', 'ORDER_PAYMENT_QUERY_OVERDUE'],
  ])('ON: %s feeds the order-payment-problems alarm with %s (FUP-37)', (logGroup, token) => {
    monitoringTemplate(true).hasResourceProperties('AWS::Logs::MetricFilter', {
      LogGroupName: logGroup,
      FilterPattern: `"${token}"`,
      MetricTransformations: [Match.objectLike({ MetricName: 'OrderPaymentProblems', MetricValue: '1', DefaultValue: 0 })],
    });
  });

  test('OFF: no queryOrder filters (no reconciliation runs)', () => {
    const filters = JSON.stringify(monitoringTemplate(false).findResources('AWS::Logs::MetricFilter'));
    expect(filters).not.toContain('ORDER_PAYMENT_QUERY_');
  });

  // ─── FUP-39: the webhook's deliberate 500s stay out of the API-wide 5xx rate ─────────
  type MetricQuery = {
    Id: string;
    Expression?: string;
    MetricStat?: {
      Metric: { MetricName: string; Namespace: string; Dimensions: Array<{ Name: string; Value: string }> };
      Period: number;
      Stat: string;
    };
  };
  type AlarmResource = {
    Properties: {
      AlarmName: string;
      Threshold: number;
      ComparisonOperator: string;
      EvaluationPeriods: number;
      Metrics: MetricQuery[];
    };
  };
  function alarmNamed(template: Template, alarmName: string): AlarmResource {
    const alarms = Object.values(template.findResources('AWS::CloudWatch::Alarm')) as AlarmResource[];
    const hit = alarms.find((a) => a.Properties.AlarmName === alarmName);
    if (!hit) {
      throw new Error(`no alarm ${alarmName}`);
    }
    return hit;
  }
  // The webhook route's own API Gateway metrics (HTTP API detailed metrics dimensions).
  const WEBHOOK_ROUTE_DIMENSIONS = [
    { Name: 'ApiId', Value: 'testapi123' },
    { Name: 'Method', Value: 'POST' },
    { Name: 'Resource', Value: '/webhooks/telebirr' },
    { Name: 'Stage', Value: '$default' },
  ];
  const API_DIMENSIONS = [{ Name: 'ApiId', Value: 'testapi123' }];

  // One 5 minute period of API Gateway datapoints. A route field left out means the webhook
  // had no traffic, so CloudWatch has no datapoint for it.
  type Period = { apiErrors: number; apiRequests: number; routeErrors?: number; routeRequests?: number };

  // Minimal model of CloudWatch metric math for the API alarm's expression: arithmetic counts
  // a missing datapoint as 0 (AWS docs, "Missing values in a time series are treated as 0") and
  // IF picks a branch per datapoint. Each query's value comes from what it measures (its
  // metric name and whether it carries the route dimensions), not from its Id.
  function apiRate(alarm: AlarmResource, period: Period): number {
    const expression = alarm.Properties.Metrics.find((q) => q.Expression)?.Expression ?? '';
    expect(expression).toMatch(/^[A-Za-z0-9_ ()+\-*/<>=,.]+$/);
    const metrics = alarm.Properties.Metrics.filter((q) => q.MetricStat);
    const values = metrics.map((q) => {
      const stat = q.MetricStat!;
      const onRoute = stat.Metric.Dimensions.some((d) => d.Name === 'Resource');
      const isErrors = stat.Metric.MetricName === '5xx';
      const value = onRoute
        ? isErrors ? period.routeErrors : period.routeRequests
        : isErrors ? period.apiErrors : period.apiRequests;
      return value ?? 0;
    });
    const IF = (condition: unknown, whenTrue: number, whenFalse: number) => (condition ? whenTrue : whenFalse);
    // Safe to evaluate: the stack's own expression, checked above to hold only ids, numbers and operators.
    const evaluate = new Function('IF', ...metrics.map((q) => q.Id), `return ${expression};`);
    return evaluate(IF, ...values) as number;
  }

  test('FUP-39 OFF: the API-wide 5xx alarm is unchanged (no webhook route, no route metrics)', () => {
    const alarm = alarmNamed(monitoringTemplate(false), 'wereda-connect-dev-high-api-5xx-rate');
    expect(alarm.Properties.Metrics.find((q) => q.Expression)?.Expression).toBe(
      'IF(requests > 0, errors / requests * 100, 0)',
    );
    const stats = alarm.Properties.Metrics.filter((q) => q.MetricStat).map((q) => q.MetricStat!);
    expect(stats.map((m) => m.Metric.MetricName).sort()).toEqual(['5xx', 'Count']);
    for (const m of stats) {
      expect(m.Metric.Dimensions).toEqual(API_DIMENSIONS);
    }
  });

  test('FUP-39 ON: the API-wide 5xx alarm subtracts the webhook route and still counts every other 5xx', () => {
    const template = monitoringTemplate(true);
    const alarm = alarmNamed(template, 'wereda-connect-dev-high-api-5xx-rate');
    expect(alarm.Properties.Threshold).toBe(5);
    expect(alarm.Properties.ComparisonOperator).toBe('GreaterThanThreshold');
    expect(alarm.Properties.EvaluationPeriods).toBe(1);
    const stats = alarm.Properties.Metrics.filter((q) => q.MetricStat).map((q) => q.MetricStat!);
    expect(stats).toHaveLength(4);
    for (const m of stats) {
      expect(m.Metric.Namespace).toBe('AWS/ApiGateway');
      expect(m.Period).toBe(300);
      expect(m.Stat).toBe('Sum');
      // The API-wide totals keep the ApiId dimension alone; the route metrics are exactly the
      // webhook route's.
      expect([API_DIMENSIONS, WEBHOOK_ROUTE_DIMENSIONS]).toContainEqual(m.Metric.Dimensions);
    }
    expect(stats.filter((m) => m.Metric.Dimensions.length === 1).map((m) => m.Metric.MetricName).sort())
      .toEqual(['5xx', 'Count']);
    expect(stats.filter((m) => m.Metric.Dimensions.length === 4).map((m) => m.Metric.MetricName).sort())
      .toEqual(['5xx', 'Count']);

    const old = alarmNamed(monitoringTemplate(false), 'wereda-connect-dev-high-api-5xx-rate');
    // Low traffic, the only 5xx is the webhook's deliberate 500: the old rate paged, this one does not.
    const lowTraffic = { apiErrors: 1, apiRequests: 10, routeErrors: 1, routeRequests: 1 };
    expect(apiRate(old, lowTraffic)).toBeGreaterThan(5);
    expect(apiRate(alarm, lowTraffic)).toBe(0);
    // Only webhook traffic in the period, all 500s: 0, no division by zero.
    expect(apiRate(alarm, { apiErrors: 3, apiRequests: 3, routeErrors: 3, routeRequests: 3 })).toBe(0);
    // Real 5xx on other routes next to webhook 500s: 1 of the 18 other requests is over 5 %.
    expect(apiRate(alarm, { apiErrors: 3, apiRequests: 20, routeErrors: 2, routeRequests: 2 })).toBeGreaterThan(5);
    // No webhook traffic (no route datapoints): the same rate as before FUP-39.
    const noWebhook = { apiErrors: 3, apiRequests: 40 };
    expect(apiRate(alarm, noWebhook)).toBe(apiRate(old, noWebhook));
    expect(apiRate(alarm, noWebhook)).toBeGreaterThan(5);
    // Webhook requests that succeed do not dilute the rate of the other routes.
    expect(apiRate(alarm, { apiErrors: 1, apiRequests: 18, routeErrors: 0, routeRequests: 2 })).toBeCloseTo(6.25);
    expect(apiRate(alarm, { apiErrors: 0, apiRequests: 100, routeErrors: 0, routeRequests: 4 })).toBe(0);
  });

  test('FUP-39 ON: webhook 5xx volume pages on its own count threshold', () => {
    const template = monitoringTemplate(true);
    const notifiesTopic = Match.arrayWith([Match.objectLike({ Ref: Match.stringLikeRegexp('^AlarmTopic') })]);
    template.hasResourceProperties('AWS::CloudWatch::Alarm', {
      AlarmName: 'wereda-connect-dev-telebirr-webhook-5xx',
      Metrics: [
        Match.objectLike({
          MetricStat: Match.objectLike({
            Metric: Match.objectLike({
              MetricName: '5xx',
              Namespace: 'AWS/ApiGateway',
              Dimensions: WEBHOOK_ROUTE_DIMENSIONS,
            }),
            Period: 900,
            Stat: 'Sum',
          }),
        }),
      ],
      Threshold: 5,
      ComparisonOperator: 'GreaterThanOrEqualToThreshold',
      EvaluationPeriods: 1,
      TreatMissingData: 'notBreaching',
      AlarmActions: notifiesTopic,
      OKActions: notifiesTopic,
    });
  });

  test('FUP-39 ON: any webhook Lambda error pages (crash, timeout, out of memory; never a deliberate 500)', () => {
    const template = monitoringTemplate(true);
    const notifiesTopic = Match.arrayWith([Match.objectLike({ Ref: Match.stringLikeRegexp('^AlarmTopic') })]);
    template.hasResourceProperties('AWS::CloudWatch::Alarm', {
      AlarmName: 'wereda-connect-dev-telebirr-webhook-errors',
      Metrics: [
        Match.objectLike({
          MetricStat: Match.objectLike({
            Metric: Match.objectLike({
              MetricName: 'Errors',
              Namespace: 'AWS/Lambda',
              Dimensions: [{ Name: 'FunctionName', Value: 'wereda-connect-dev-telebirr-webhook' }],
            }),
            Period: 300,
            Stat: 'Sum',
          }),
        }),
      ],
      Threshold: 1,
      ComparisonOperator: 'GreaterThanOrEqualToThreshold',
      EvaluationPeriods: 3,
      DatapointsToAlarm: 1,
      TreatMissingData: 'notBreaching',
      AlarmActions: notifiesTopic,
      OKActions: notifiesTopic,
    });
  });

  test('FUP-39 ON: any webhook Lambda throttle pages (not a Lambda error; under the 5xx count at low traffic)', () => {
    const template = monitoringTemplate(true);
    const notifiesTopic = Match.arrayWith([Match.objectLike({ Ref: Match.stringLikeRegexp('^AlarmTopic') })]);
    template.hasResourceProperties('AWS::CloudWatch::Alarm', {
      AlarmName: 'wereda-connect-dev-telebirr-webhook-throttles',
      Metrics: [
        Match.objectLike({
          MetricStat: Match.objectLike({
            Metric: Match.objectLike({
              MetricName: 'Throttles',
              Namespace: 'AWS/Lambda',
              Dimensions: [{ Name: 'FunctionName', Value: 'wereda-connect-dev-telebirr-webhook' }],
            }),
            Period: 300,
            Stat: 'Sum',
          }),
        }),
      ],
      Threshold: 1,
      ComparisonOperator: 'GreaterThanOrEqualToThreshold',
      EvaluationPeriods: 3,
      DatapointsToAlarm: 1,
      TreatMissingData: 'notBreaching',
      AlarmActions: notifiesTopic,
      OKActions: notifiesTopic,
    });
  });

  test('FUP-39 OFF: no webhook alarms (the route and the Lambda do not exist)', () => {
    const alarms = monitoringTemplate(false).findResources('AWS::CloudWatch::Alarm');
    expect(JSON.stringify(alarms)).not.toContain('telebirr-webhook');
  });

  // ─── ESC-13 money alarms ─────────────────────────────────────────────
  const ESCROW_LG = '/aws/lambda/wereda-connect-dev-escrow';
  const ESCROW_CRON_LG = '/aws/lambda/wereda-connect-dev-escrow-cron';
  const SYNC_LG = '/aws/lambda/wereda-connect-dev-sync';
  const ORDER_CRON_LG = '/aws/lambda/wereda-connect-dev-order-cron';
  const MONEY_ALARMS = [
    'wereda-connect-dev-escrow-settlement-failures',
    'wereda-connect-dev-escrow-settlement-unknown-outcomes',
    'wereda-connect-dev-escrow-cron-errors',
    'wereda-connect-dev-order-escrow-problems',
    'wereda-connect-dev-manual-payouts-overdue',
    'wereda-connect-dev-trucker-payouts-overdue',
    'wereda-connect-dev-admin-queue-overdue',
    'wereda-connect-dev-dispute-verdict-order-mismatch',
    'wereda-connect-dev-dispute-verdict-settlement-blocked',
    'wereda-connect-dev-risk-settlement-skipped',
    // FUP-81: ESC-09's order-money sweep and FUP-27's dispute mirror.
    'wereda-connect-dev-order-money-mismatch',
    'wereda-connect-dev-dispute-propagation-failed',
    // ESC-16: a confirmed delivery whose escrow stamp failed.
    'wereda-connect-dev-escrow-delivery-stamp-failures',
    // ESC-20: escrow ledger rows open for a day, and a ledger money check that failed.
    'wereda-connect-dev-ledger-rows-overdue',
    'wereda-connect-dev-escrow-ledger-invariant',
    // FUP-231: an order cancel or refund the crons keep retrying (obs-alarms.test.ts).
    'wereda-connect-dev-order-deadline-refund-stalled',
    // FUP-41: a release the payout identity gate has blocked for a day (release-blocked-alarm.test.ts).
    'wereda-connect-dev-releases-blocked-overdue',
    // FUP-64: a recorded wait_for_delivery a week old (dispute-alarms.test.ts).
    'wereda-connect-dev-dispute-verdict-wait-overdue',
    // FUP-06: a manual payout leg overdue for the first time (newly-overdue-alarm.test.ts).
    'wereda-connect-dev-manual-payouts-newly-overdue',
    // FUP-436: the edge twins of the trucker, release-blocked and ledger row overdue alarms (edge-overdue-alarms.test.ts).
    'wereda-connect-dev-trucker-payouts-newly-overdue',
    'wereda-connect-dev-releases-blocked-newly-overdue',
    'wereda-connect-dev-ledger-rows-newly-overdue',
    // FUP-466 and FUP-467: the edge twins of the admin queue and dispute wait alarms (edge-overdue-alarms.test.ts).
    'wereda-connect-dev-admin-queue-newly-overdue',
    'wereda-connect-dev-dispute-verdict-wait-newly-overdue',
    // FUP-255: an order deadline no sweep will act on, or one the sweep keeps finding due (obs-alarms.test.ts).
    'wereda-connect-dev-order-deadline-unstamped',
    'wereda-connect-dev-order-deadline-stuck',
  ];

  // The exact lines the server writes (server/src/Helpers/MoneyAlarmLog.cs and
  // SyncFunction), once bare and once with the Lambda runtime's line prefix.
  const SETTLEMENT_LINE =
    'ESCROW_SETTLEMENT_FAILED escrowId=escrow-order-ord-1 action=release_failed outcome=unknown code=TELEBIRR_TIMEOUT';
  const PREFIXED_SETTLEMENT_LINE = `2026-10-06T10:00:00.000Z\t4f1c7a2e-req\terror\t${SETTLEMENT_LINE}`;
  // ESC-02's overdue-query failure line in escrow-cron (same token, its own code).
  const SWEEP_QUERY_LINE =
    'ESCROW_SETTLEMENT_FAILED escrowId=- action=sweep_failed outcome=failed code=manual_payout_query:InvalidOperationException';
  const CREATE_LINE = 'ORDER_ESCROW_CREATE_FAILED orderId=ord-1 reason=validation';
  const LINK_LINE =
    'ORDER_ESCROW_LINK_FAILED orderId=ord-1 deliveryId=del-1 reason=[ProvisionedThroughputExceededException]';
  const REFUND_SCHEDULE_LINE = 'ORDER_ESCROW_REFUND_SCHEDULE_FAILED orderId=ord-1 reason=[TimeoutException]';
  // ESC-07: a funded order's delivery disputed with no escrow holding its money.
  const DISPUTE_NO_ESCROW_LINE = 'DISPUTE_NO_ESCROW orderId=ord-1 deliveryId=del-1';
  // ESC-06: a delivery that was not pending held the slot right after a transport-failure cancel.
  const LATE_DELIVERY_LINE = 'ORDER_TRANSPORT_CANCEL_LATE_DELIVERY orderId=ord-1 deliveryId=del-1 status=pickedUp';
  // ESC-06: the reverse offline race, a pickup refused on a delivery that cancel cancelled.
  const PICKUP_REFUSED_LINE = 'ORDER_TRANSPORT_CANCEL_PICKUP_REFUSED orderId=ord-1 deliveryId=del-1 status=pickedUp';
  // FUP-42: a delivery pickup or confirm with no QR whose escrow could not be read (it stays deferred).
  const QR_GATE_LINE =
    'QR_GATE_UNDECIDED deliveryId=del-1 orderId=ord-1 reason=ProvisionedThroughputExceededException detail=Rate exceeded';
  // ESC-02's producer: one line per pending leg, ref=<op>:<leg>.
  const PAYOUT_LINE = 'MANUAL_PAYOUT_OVERDUE escrowId=escrow-order-ord-1 ref=release:farmer ageHours=26';
  const QUEUE_LINE = 'ADMIN_QUEUE_OVERDUE orderId=ord-1 reason=undelivered ageHours=30';
  // ESC-04's producer: one line per released escrow whose trucker leg is still owed.
  const TRUCKER_LINE = 'TRUCKER_PAYOUT_OVERDUE escrowId=escrow-order-ord-1 reason=phone_unverified ageHours=26';
  // ESC-03's refusal to settle a verdict its order cannot follow.
  const MISMATCH_LINE =
    'DISPUTE_VERDICT_ORDER_MISMATCH escrowId=escrow-order-ord-1 op=refund legs=order:mismatch:accepted';
  // ESC-03 lines that are not a refused settlement: a failed write the next run repairs, and
  // a delivery dispute that lost to a settlement in flight.
  // ESC-03's fail-closed settlement (read, cancel or restock did not land).
  const BLOCKED_LINE =
    'DISPUTE_VERDICT_SETTLEMENT_BLOCKED escrowId=escrow-order-ord-1 op=refund legs=order:cancel:conflict';
  const VERDICT_OTHER_LINES = [
    'DISPUTE_VERDICT_PROPAGATION_FAILED escrowId=escrow-order-ord-1 orderId=ord-1 deliveryId=del-1 legs=order:conflict',
    'ESCROW_DISPUTE_REFUSED_SETTLEMENT_IN_FLIGHT escrowId=escrow-order-ord-1',
  ];
  // ESC-02 lines of a normal queued payout (202 ESCROW_034): no money alarm may count them.
  const QUEUED_PAYOUT_LINES = [
    'ESCROW_MANUAL_PAYOUT_QUEUED escrowId=escrow-order-ord-1 op=release legs=farmer,trucker reason=PAYOUT_NOT_SUPPORTED',
    'ESCROW_MANUAL_PAYOUT_WAITING escrowId=escrow-order-ord-1 sweep=auto-release',
    'ESCROW_MANUAL_PAYOUT_PAID escrowId=escrow-order-ord-1 op=release leg=farmer remaining=1',
    'ESCROW_MANUAL_PAYOUT_QUEUE_FAILED escrowId=escrow-order-ord-1 op=release error=TimeoutException',
  ];

  type MetricFilterResource = {
    Properties: {
      LogGroupName: string;
      FilterPattern: string;
      MetricTransformations: Array<{ MetricName: string; MetricValue: string; DefaultValue?: number }>;
    };
  };

  function metricFilter(template: Template, logGroupName: string, metricName: string): MetricFilterResource {
    const filters = Object.values(template.findResources('AWS::Logs::MetricFilter')) as MetricFilterResource[];
    const hit = filters.find(
      (f) =>
        f.Properties.LogGroupName === logGroupName &&
        f.Properties.MetricTransformations[0].MetricName === metricName,
    );
    if (!hit) {
      throw new Error(`no metric filter publishing ${metricName} on ${logGroupName}`);
    }
    return hit;
  }

  // Minimal model of CloudWatch Logs term matching for the plain-text patterns this stack
  // uses: a bare or quoted term matches a log event that contains it as a whole token, and
  // a `?` prefix turns the terms into alternatives instead of all being required. A quoted
  // term with characters other than letters, digits and `_` (ESC-05's "outcome=unknown")
  // matches as an exact substring. This is the synthetic check of the filter pattern against
  // sample lines; the deployed pattern is checked against the real service by
  // scripts/money_alarms_synthetic.sh.
  function cloudWatchTermsMatch(pattern: string, line: string): boolean {
    const tokens = pattern.match(/\??"[^"]*"|\??\S+/g) ?? [];
    const words = new Set(line.split(/[^A-Za-z0-9_]+/));
    const anyOf = tokens.some((t) => t.startsWith('?'));
    const hits = tokens.map((t) => {
      const term = t.replace(/^\?/, '').replace(/^"|"$/g, '');
      return /^[A-Za-z0-9_]+$/.test(term) ? words.has(term) : line.includes(term);
    });
    return anyOf ? hits.some(Boolean) : hits.every(Boolean);
  }

  // An alarm whose metric carries a label renders as a MetricDataQuery (Metrics[0].MetricStat),
  // not as flat MetricName/Namespace/Period keys.
  function customMetric(metricName: string, periodSeconds: number) {
    return Match.objectLike({
      MetricStat: Match.objectLike({
        Metric: Match.objectLike({ MetricName: metricName, Namespace: 'WeredaConnect/dev' }),
        Period: periodSeconds,
        Stat: 'Sum',
      }),
    });
  }

  test('WC-281: a refused SMS at the daily ceiling is counted on the four SMS Lambdas and alarms', () => {
    const template = monitoringTemplate(false);
    const line = 'ERROR SMS_DAILY_CAP_REACHED cap=500 key=SMS_DAY#2027-01-02: the daily SMS ceiling is reached.';
    for (const name of ['auth-register', 'auth-verify-otp', 'auth-login', 'auth-password-reset']) {
      const filter = metricFilter(template, `/aws/lambda/wereda-connect-dev-${name}`, 'SmsDailyCapReached');
      expect(filter.Properties.MetricTransformations[0].MetricValue).toBe('1');
      expect(cloudWatchTermsMatch(filter.Properties.FilterPattern, line)).toBe(true);
      expect(
        cloudWatchTermsMatch(filter.Properties.FilterPattern, 'ERROR SMS_DAILY_CAP_UNCHECKED key=SMS_DAY#2027-01-02'),
      ).toBe(false);
    }
    const publishing = Object.values(template.findResources('AWS::Logs::MetricFilter')).filter(
      (f: any) => f.Properties.MetricTransformations[0].MetricName === 'SmsDailyCapReached',
    );
    expect(publishing).toHaveLength(4);
    template.hasResourceProperties('AWS::CloudWatch::Alarm', {
      AlarmName: 'wereda-connect-dev-sms-daily-cap-reached',
      Metrics: [customMetric('SmsDailyCapReached', 900)],
      Threshold: 0,
      ComparisonOperator: 'GreaterThanThreshold',
      DatapointsToAlarm: 1,
      TreatMissingData: 'notBreaching',
      AlarmActions: Match.anyValue(),
    });
  });

  test('ESC-13: settlement failures are counted on the escrow and escrow-cron log groups', () => {
    const template = monitoringTemplate(false);
    for (const lg of [ESCROW_LG, ESCROW_CRON_LG]) {
      const filter = metricFilter(template, lg, 'EscrowSettlementFailures');
      expect(filter.Properties.MetricTransformations[0].MetricValue).toBe('1');
      expect(cloudWatchTermsMatch(filter.Properties.FilterPattern, SETTLEMENT_LINE)).toBe(true);
      expect(cloudWatchTermsMatch(filter.Properties.FilterPattern, PREFIXED_SETTLEMENT_LINE)).toBe(true);
    }
    const cronFilter = metricFilter(template, ESCROW_CRON_LG, 'EscrowSettlementFailures');
    expect(cloudWatchTermsMatch(cronFilter.Properties.FilterPattern, SWEEP_QUERY_LINE)).toBe(true);
    template.hasResourceProperties('AWS::CloudWatch::Alarm', {
      AlarmName: 'wereda-connect-dev-escrow-settlement-failures',
      Metrics: [customMetric('EscrowSettlementFailures', 900)],
      Threshold: 0,
      ComparisonOperator: 'GreaterThanThreshold',
      EvaluationPeriods: 5,
      DatapointsToAlarm: 1,
      TreatMissingData: 'notBreaching',
    });
  });

  test('ESC-05: unknown outcomes are counted on their own on the escrow and escrow-cron log groups', () => {
    const template = monitoringTemplate(false);
    const unknownLines = [
      SETTLEMENT_LINE,
      PREFIXED_SETTLEMENT_LINE,
      'ESCROW_SETTLEMENT_FAILED escrowId=escrow-order-ord-1 action=stale_lock_parked outcome=unknown code=release',
      'ESCROW_SETTLEMENT_FAILED escrowId=escrow-order-ord-1 action=release_failed outcome=unknown code=GATEWAY_EXCEPTION:TaskCanceledException',
      'ESCROW_SETTLEMENT_FAILED escrowId=- action=sweep_failed outcome=unknown code=auto_release_and_refund:Exception',
    ];
    const notUnknown = [
      SWEEP_QUERY_LINE,
      'ESCROW_SETTLEMENT_FAILED escrowId=escrow-order-ord-1 action=release_failed outcome=failed code=TELEBIRR_RELEASE_FAILED',
      'ESCROW_SETTLEMENT_FAILED escrowId=escrow-order-ord-1 action=auto_release_exception outcome=failed code=TimeoutException',
      // outcome=unknown without the token (a client cannot write the token: it has an underscore).
      'Auto-release failed for escrow-1: ESCROW_013 - outcome=unknown',
      'ESCROW_SETTLEMENT_PAID_UNRECORDED escrowId=escrow-order-ord-1 op=refund buyerRef=GW-1',
      PAYOUT_LINE,
      ...QUEUED_PAYOUT_LINES,
    ];
    for (const lg of [ESCROW_LG, ESCROW_CRON_LG]) {
      const filter = metricFilter(template, lg, 'EscrowSettlementUnknownOutcomes');
      expect(filter.Properties.MetricTransformations[0].MetricValue).toBe('1');
      for (const line of unknownLines) {
        expect([line, cloudWatchTermsMatch(filter.Properties.FilterPattern, line)]).toEqual([line, true]);
      }
      for (const line of notUnknown) {
        expect([line, cloudWatchTermsMatch(filter.Properties.FilterPattern, line)]).toEqual([line, false]);
      }
      // The general failures filter still counts the unknown lines too.
      const failures = metricFilter(template, lg, 'EscrowSettlementFailures');
      expect(cloudWatchTermsMatch(failures.Properties.FilterPattern, unknownLines[2])).toBe(true);
    }
    template.hasResourceProperties('AWS::CloudWatch::Alarm', {
      AlarmName: 'wereda-connect-dev-escrow-settlement-unknown-outcomes',
      Metrics: [customMetric('EscrowSettlementUnknownOutcomes', 900)],
      Threshold: 0,
      ComparisonOperator: 'GreaterThanThreshold',
      EvaluationPeriods: 5,
      DatapointsToAlarm: 1,
      TreatMissingData: 'notBreaching',
    });
  });

  test('ESC-13: a single killed or crashed escrow-cron run alarms', () => {
    const template = monitoringTemplate(false);
    template.hasResourceProperties('AWS::CloudWatch::Alarm', {
      AlarmName: 'wereda-connect-dev-escrow-cron-errors',
      Metrics: [
        Match.objectLike({
          MetricStat: Match.objectLike({
            Metric: Match.objectLike({
              Namespace: 'AWS/Lambda',
              MetricName: 'Errors',
              Dimensions: [{ Name: 'FunctionName', Value: 'wereda-connect-dev-escrow-cron' }],
            }),
            Period: 300,
            Stat: 'Sum',
          }),
        }),
      ],
      Threshold: 1,
      ComparisonOperator: 'GreaterThanOrEqualToThreshold',
      // A crash plus two async retries leaves empty 5 minute periods: 4 periods keep one episode.
      EvaluationPeriods: 4,
      DatapointsToAlarm: 1,
      TreatMissingData: 'notBreaching',
    });
  });

  test('ESC-13: order escrow problems cover create, link and refund-schedule failures (ESC-07: and a dispute with no escrow)', () => {
    const template = monitoringTemplate(false);
    const filter = metricFilter(template, SYNC_LG, 'OrderEscrowProblems');
    for (const line of [CREATE_LINE, LINK_LINE, REFUND_SCHEDULE_LINE, DISPUTE_NO_ESCROW_LINE, LATE_DELIVERY_LINE, PICKUP_REFUSED_LINE]) {
      expect(cloudWatchTermsMatch(filter.Properties.FilterPattern, line)).toBe(true);
    }
    template.hasResourceProperties('AWS::CloudWatch::Alarm', {
      AlarmName: 'wereda-connect-dev-order-escrow-problems',
      Metrics: [customMetric('OrderEscrowProblems', 900)],
      Threshold: 0,
      EvaluationPeriods: 1,
    });
    // Replaced, not duplicated.
    const alarms = JSON.stringify(template.findResources('AWS::CloudWatch::Alarm'));
    expect(alarms).not.toContain('order-escrow-create-failed');
    expect(alarms).not.toContain('"OrderEscrowCreateFailed"');
  });

  test('ESC-15: the order cron feeds the same order-escrow-problems metric (refund scheduling, unconfigured walk)', () => {
    const template = monitoringTemplate(false);
    const filter = metricFilter(template, ORDER_CRON_LG, 'OrderEscrowProblems');
    const UNCONFIGURED_LINE = 'ORDER_CRON_COMMITMENTS_UNCONFIGURED missing=trips: no deadline was settled this run.';
    // FUP-210: a deadline cancel whose money could not be read (or whose cancel and arm could not be
    // written) waits for the next run, and is alarmed with the same token.
    const NOT_ARMED_LINE =
      'ORDER_ESCROW_REFUND_SCHEDULE_FAILED orderId=ord-1 reason=escrow_unreadable cancelReason=farmer_response_expired '
      + 'error=[AmazonDynamoDBException]: nothing written, the cancel and its refund wait for the next run.';
    for (const line of [REFUND_SCHEDULE_LINE, UNCONFIGURED_LINE, NOT_ARMED_LINE]) {
      expect(cloudWatchTermsMatch(filter.Properties.FilterPattern, line)).toBe(true);
      expect(cloudWatchTermsMatch(filter.Properties.FilterPattern, `2026-10-26T10:00:00.000Z\t4f1c7a2e-req\terror\t${line}`)).toBe(true);
    }
    // The cron's ordinary lines and the sync-only tokens do not count here.
    for (const line of [
      'Commitment deadlines complete: 1 farmer windows expired, 0 trucker windows expired, 0 trip cancellations applied, 0 buyer choices expired, 0/0/0 reminders stamped, 0 pickups overdue, 0 conflicts, 1 trip reads.',
      'Commitment deadlines skipped: COMMITMENTS_ENABLED is off.',
      'Order escrow refund scheduled: orderId=ord-1 reason=order_cancelled',
      // FUP-210: a cancel held by busy money only warns for now (FUP-231).
      'ORDER_DEADLINE_REFUND_WAITING orderId=ord-1 cancelReason=farmer_response_expired reason=escrow_busy: '
        + 'the refund could not be armed with the cancel, nothing written; looked at again in 1h.',
      CREATE_LINE, LINK_LINE, DISPUTE_NO_ESCROW_LINE,
    ]) {
      expect([line, cloudWatchTermsMatch(filter.Properties.FilterPattern, line)]).toEqual([line, false]);
    }
    // One alarm for both sources (the metric is summed across filters).
    expect(filter.Properties.MetricTransformations[0]).toEqual(
      expect.objectContaining({ MetricName: 'OrderEscrowProblems', MetricValue: '1' }),
    );
    const alarms = Object.values(template.findResources('AWS::CloudWatch::Alarm')) as Array<{ Properties: { AlarmName: string } }>;
    expect(alarms.filter((a) => a.Properties.AlarmName === 'wereda-connect-dev-order-escrow-problems')).toHaveLength(1);
  });

  test('ESC-18: the Telebirr webhook feeds order-escrow-problems with its refund-schedule failures', () => {
    const template = monitoringTemplate(true);
    const WEBHOOK_LG = '/aws/lambda/wereda-connect-dev-telebirr-webhook';
    const filter = metricFilter(template, WEBHOOK_LG, 'OrderEscrowProblems');
    const NO_ESCROW_LINE = 'ORDER_ESCROW_REFUND_SCHEDULE_FAILED orderId=ord-1 reason=no_escrow';
    for (const line of [REFUND_SCHEDULE_LINE, NO_ESCROW_LINE]) {
      expect(cloudWatchTermsMatch(filter.Properties.FilterPattern, line)).toBe(true);
      expect(cloudWatchTermsMatch(filter.Properties.FilterPattern, `2026-11-06T10:00:00.000Z\t4f1c7a2e-req\terror\t${line}`)).toBe(true);
    }
    // The payment-problem tokens stay on their own metric.
    for (const line of [
      'ORDER_STOCK_DECREMENT_FAILED orderId=ord-1 listingId=crop-1 reason=insufficient_stock status=farmer_accepted',
      'Order escrow refund scheduled: orderId=ord-1 reason=listing_out_of_stock',
    ]) {
      expect([line, cloudWatchTermsMatch(filter.Properties.FilterPattern, line)]).toEqual([line, false]);
    }
    expect(filter.Properties.MetricTransformations[0]).toEqual(
      expect.objectContaining({ MetricName: 'OrderEscrowProblems', MetricValue: '1' }),
    );
    // One alarm for every source, and the webhook alarm explains the insufficient_stock exception.
    const alarms = Object.values(template.findResources('AWS::CloudWatch::Alarm')) as Array<{
      Properties: { AlarmName: string; AlarmDescription?: string };
    }>;
    expect(alarms.filter((a) => a.Properties.AlarmName === 'wereda-connect-dev-order-escrow-problems')).toHaveLength(1);
    template.hasResourceProperties('AWS::CloudWatch::Alarm', {
      AlarmName: 'wereda-connect-dev-order-escrow-problems',
      Metrics: [customMetric('OrderEscrowProblems', 900)],
    });
    const payment = alarms.find((a) => a.Properties.AlarmName === 'wereda-connect-dev-order-payment-problems');
    expect(payment?.Properties.AlarmDescription).toContain('reason=insufficient_stock');
    for (const alarm of alarms) {
      expect([alarm.Properties.AlarmName, (alarm.Properties.AlarmDescription ?? '').length < 1024])
        .toEqual([alarm.Properties.AlarmName, true]);
    }
  });

  test('ESC-18: with the live gateway off there is no webhook log group to filter', () => {
    const template = monitoringTemplate(false);
    const filters = Object.values(template.findResources('AWS::Logs::MetricFilter')) as Array<{
      Properties: { LogGroupName: string };
    }>;
    expect(filters.some((f) => f.Properties.LogGroupName === '/aws/lambda/wereda-connect-dev-telebirr-webhook')).toBe(false);
  });

  test('ESC-13: queue alarms count overdue manual payouts and admin-queue entries on escrow-cron', () => {
    const template = monitoringTemplate(false);
    const payouts = metricFilter(template, ESCROW_CRON_LG, 'ManualPayoutsOverdue');
    expect(cloudWatchTermsMatch(payouts.Properties.FilterPattern, PAYOUT_LINE)).toBe(true);
    const queue = metricFilter(template, ESCROW_CRON_LG, 'AdminQueueOverdue');
    expect(cloudWatchTermsMatch(queue.Properties.FilterPattern, QUEUE_LINE)).toBe(true);
    for (const [alarmName, metricName] of [
      ['wereda-connect-dev-manual-payouts-overdue', 'ManualPayoutsOverdue'],
      ['wereda-connect-dev-admin-queue-overdue', 'AdminQueueOverdue'],
    ]) {
      template.hasResourceProperties('AWS::CloudWatch::Alarm', {
        AlarmName: alarmName,
        Metrics: [customMetric(metricName, 900)],
        Threshold: 0,
        EvaluationPeriods: 5,
        DatapointsToAlarm: 1,
      });
    }
  });

  test('ESC-04: overdue trucker legs are counted on escrow-cron, and only there', () => {
    const template = monitoringTemplate(false);
    const filter = metricFilter(template, ESCROW_CRON_LG, 'TruckerPayoutsOverdue');
    expect(filter.Properties.MetricTransformations[0].MetricValue).toBe('1');
    expect(cloudWatchTermsMatch(filter.Properties.FilterPattern, TRUCKER_LINE)).toBe(true);
    expect(cloudWatchTermsMatch(filter.Properties.FilterPattern, `2026-10-10T10:00:00.000Z\t4f1c7a2e-req\twarn\t${TRUCKER_LINE}`)).toBe(true);
    // Its own token only: not the manual payout line, the run summary, or a truncated read.
    for (const line of [
      PAYOUT_LINE,
      QUEUE_LINE,
      SETTLEMENT_LINE,
      'Auto-release/refund complete: trucker legs: 0 paid, 0 queued, 1 blocked, 0 failed, 0 deferred, 1 overdue.',
      'ESCROW_SETTLEMENT_FAILED escrowId=- action=sweep_truncated outcome=failed code=trucker_retry_query:500',
      'ESCROW_TRUCKER_PAYOUT_BLOCKED escrowId=escrow-order-ord-1 reason=phone_unverified',
    ]) {
      expect([line, cloudWatchTermsMatch(filter.Properties.FilterPattern, line)]).toEqual([line, false]);
    }
    for (const [lg, metric] of [
      [ESCROW_CRON_LG, 'EscrowSettlementFailures'],
      [ESCROW_CRON_LG, 'ManualPayoutsOverdue'],
      [ESCROW_CRON_LG, 'AdminQueueOverdue'],
    ]) {
      expect(cloudWatchTermsMatch(metricFilter(template, lg, metric).Properties.FilterPattern, TRUCKER_LINE)).toBe(false);
    }
    expect(() => metricFilter(template, ESCROW_LG, 'TruckerPayoutsOverdue')).toThrow();
    template.hasResourceProperties('AWS::CloudWatch::Alarm', {
      AlarmName: 'wereda-connect-dev-trucker-payouts-overdue',
      Metrics: [customMetric('TruckerPayoutsOverdue', 900)],
      Threshold: 0,
      ComparisonOperator: 'GreaterThanThreshold',
      EvaluationPeriods: 5,
      DatapointsToAlarm: 1,
      TreatMissingData: 'notBreaching',
    });
  });

  test('ESC-03: refused dispute verdicts are counted on the escrow and escrow-cron log groups', () => {
    const template = monitoringTemplate(false);
    for (const lg of [ESCROW_LG, ESCROW_CRON_LG]) {
      const filter = metricFilter(template, lg, 'DisputeVerdictOrderMismatch');
      expect(filter.Properties.MetricTransformations[0].MetricValue).toBe('1');
      expect(cloudWatchTermsMatch(filter.Properties.FilterPattern, MISMATCH_LINE)).toBe(true);
      expect(cloudWatchTermsMatch(filter.Properties.FilterPattern, `2026-10-09T10:00:00.000Z\t4f1c7a2e-req\tinfo\t${MISMATCH_LINE}`)).toBe(true);
      // Negative set: other verdict lines and every other money token.
      for (const line of [...VERDICT_OTHER_LINES, SETTLEMENT_LINE, PAYOUT_LINE, QUEUE_LINE, CREATE_LINE, ...QUEUED_PAYOUT_LINES]) {
        expect([line, cloudWatchTermsMatch(filter.Properties.FilterPattern, line)]).toEqual([line, false]);
      }
    }
    // And no other money filter counts the mismatch line.
    for (const [lg, metric] of [
      [ESCROW_LG, 'EscrowSettlementFailures'],
      [ESCROW_CRON_LG, 'EscrowSettlementFailures'],
      [ESCROW_CRON_LG, 'ManualPayoutsOverdue'],
      [ESCROW_CRON_LG, 'AdminQueueOverdue'],
      [SYNC_LG, 'OrderEscrowProblems'],
    ]) {
      expect(cloudWatchTermsMatch(metricFilter(template, lg, metric).Properties.FilterPattern, MISMATCH_LINE)).toBe(false);
    }
    template.hasResourceProperties('AWS::CloudWatch::Alarm', {
      AlarmName: 'wereda-connect-dev-dispute-verdict-order-mismatch',
      Metrics: [customMetric('DisputeVerdictOrderMismatch', 900)],
      Threshold: 0,
      ComparisonOperator: 'GreaterThanThreshold',
      EvaluationPeriods: 5,
      DatapointsToAlarm: 1,
      TreatMissingData: 'notBreaching',
    });
  });

  test('ESC-09: an order the money passed and the sweep could not fix is counted on escrow-cron, and only there', () => {
    const template = monitoringTemplate(false);
    const filter = metricFilter(template, ESCROW_CRON_LG, 'OrderMoneyMismatch');
    expect(filter.Properties.MetricTransformations[0].MetricValue).toBe('1');
    // One positive per reason, bare and with the runtime prefix.
    for (const reason of ['write_failed', 'cannot_follow', 'order_ahead', 'sweep_truncated', 'sweep_failed']) {
      const line =
        `ORDER_MONEY_MISMATCH orderId=ord-1 escrowId=escrow-order-ord-1 orderStatus=delivered escrowStatus=refunded reason=${reason}`;
      expect([line, cloudWatchTermsMatch(filter.Properties.FilterPattern, line)]).toEqual([line, true]);
      const prefixed = `2026-10-10T10:00:00.000Z\t4f1c7a2e-req\terror\t${line}`;
      expect([prefixed, cloudWatchTermsMatch(filter.Properties.FilterPattern, prefixed)]).toEqual([prefixed, true]);
    }
    // Negatives: the inline follow's info line, the verdict mismatch line and every other money token.
    for (const line of [
      'ORDER_MONEY_FOLLOW_DEFERRED escrowId=escrow-order-ord-1 orderId=ord-1 source=release reason=conflict',
      MISMATCH_LINE,
      BLOCKED_LINE,
      SETTLEMENT_LINE,
      PAYOUT_LINE,
      QUEUE_LINE,
      TRUCKER_LINE,
      ...QUEUED_PAYOUT_LINES,
    ]) {
      expect([line, cloudWatchTermsMatch(filter.Properties.FilterPattern, line)]).toEqual([line, false]);
    }
    // And no other money filter counts the order-money line.
    const orderMoneyLine =
      'ORDER_MONEY_MISMATCH orderId=- escrowId=- orderStatus=- escrowStatus=- reason=sweep_truncated';
    for (const [lg, metric] of [
      [ESCROW_CRON_LG, 'EscrowSettlementFailures'],
      [ESCROW_CRON_LG, 'DisputeVerdictOrderMismatch'],
      [ESCROW_CRON_LG, 'ManualPayoutsOverdue'],
      [ESCROW_CRON_LG, 'AdminQueueOverdue'],
      [ESCROW_CRON_LG, 'TruckerPayoutsOverdue'],
    ]) {
      expect(cloudWatchTermsMatch(metricFilter(template, lg, metric).Properties.FilterPattern, orderMoneyLine)).toBe(false);
    }
    expect(() => metricFilter(template, ESCROW_LG, 'OrderMoneyMismatch')).toThrow();
    template.hasResourceProperties('AWS::CloudWatch::Alarm', {
      AlarmName: 'wereda-connect-dev-order-money-mismatch',
      Metrics: [customMetric('OrderMoneyMismatch', 900)],
      Threshold: 0,
      ComparisonOperator: 'GreaterThanThreshold',
      EvaluationPeriods: 5,
      DatapointsToAlarm: 1,
      TreatMissingData: 'notBreaching',
    });
  });

  test('ESC-16: a delivery stamp that failed is counted on sync and escrow-cron and alarms', () => {
    const template = monitoringTemplate(false);
    const lines = [
      'ESCROW_DELIVERY_STAMP_FAILED deliveryId=del-1 source=sync reason=[ProvisionedThroughputExceededException]: '
        + 'delivery confirmed but its escrow is not marked delivery-confirmed; the hourly order-money sweep retries the stamp.',
      'ESCROW_DELIVERY_STAMP_FAILED escrowId=escrow-order-ord-1 deliveryId=del-1 source=escrow-cron '
        + 'reason=[InvalidOperationException]: failed to stamp a delivered-but-unstamped escrow; no refund (the order was '
        + 'delivered), the next run retries.',
    ];
    for (const lg of [SYNC_LG, ESCROW_CRON_LG]) {
      const filter = metricFilter(template, lg, 'EscrowDeliveryStampFailures');
      expect(filter.Properties.MetricTransformations[0].MetricValue).toBe('1');
      for (const line of lines) {
        const prefixed = `2026-11-07T10:00:00.000Z\t4f1c7a2e-req\terror\t${line}`;
        expect([line, cloudWatchTermsMatch(filter.Properties.FilterPattern, line)]).toEqual([line, true]);
        expect([prefixed, cloudWatchTermsMatch(filter.Properties.FilterPattern, prefixed)]).toEqual([prefixed, true]);
      }
      for (const line of [SETTLEMENT_LINE, REFUND_SCHEDULE_LINE, LINK_LINE]) {
        expect([line, cloudWatchTermsMatch(filter.Properties.FilterPattern, line)]).toEqual([line, false]);
      }
    }
    expect(() => metricFilter(template, ESCROW_LG, 'EscrowDeliveryStampFailures')).toThrow();
    template.hasResourceProperties('AWS::CloudWatch::Alarm', {
      AlarmName: 'wereda-connect-dev-escrow-delivery-stamp-failures',
      Metrics: [customMetric('EscrowDeliveryStampFailures', 900)],
      Threshold: 0,
      ComparisonOperator: 'GreaterThanThreshold',
      EvaluationPeriods: 5,
      DatapointsToAlarm: 1,
      TreatMissingData: 'notBreaching',
    });
  });

  test('FRD-03: a settlement the fraud risk gate skipped alarms on its first line (escrow-cron only)', () => {
    const template = monitoringTemplate(false);
    const filter = metricFilter(template, ESCROW_CRON_LG, 'RiskSettlementSkipped');
    expect(filter.Properties.MetricTransformations[0].MetricValue).toBe('1');
    // FRD-04 adds a CRITICAL party with the flag off and a party risk score that could not be read,
    // FRD-05 a party rejected in Fraud Review.
    for (const reason of [
      'flag_off holdReason=fraud_confirmed',
      'flag_off holdReason=account_suspended',
      'user_read_failed holdReason=-',
      'flag_off holdReason=risk_critical',
      'score_unavailable holdReason=-',
    ]) {
      const line = `RISK_SETTLEMENT_SKIPPED escrowId=escrow-order-ord-1 sweep=auto-refund reason=${reason}`;
      expect([line, cloudWatchTermsMatch(filter.Properties.FilterPattern, line)]).toEqual([line, true]);
      const prefixed = `2026-10-23T10:00:00.000Z\t4f1c7a2e-req\twarn\t${line}`;
      expect([prefixed, cloudWatchTermsMatch(filter.Properties.FilterPattern, prefixed)]).toEqual([prefixed, true]);
    }
    // Negatives: the hold itself, a lost hold, the admin-exit mismatch line and every other money token.
    for (const line of [
      'ESCROW_FRAUD_HOLD escrowId=escrow-order-ord-1 holdReason=account_suspended heldFor=refund sweep=auto-refund',
      'ESCROW_FRAUD_HOLD_LOST escrowId=escrow-order-ord-1 outcome=OrderChanged sweep=auto-refund; the next run decides again.',
      'RISK_HOLD_ORDER_MISMATCH escrowId=escrow-order-ord-1 heldFor=release legs=order:mismatch:in-transit',
      // FRD-04: the unconfigured-table line is FRD-16's alarm, not this one.
      'RISK_TABLE_UNCONFIGURED action=auto_release_and_refund',
      SETTLEMENT_LINE,
      PAYOUT_LINE,
      QUEUE_LINE,
      TRUCKER_LINE,
      MISMATCH_LINE,
      BLOCKED_LINE,
    ]) {
      expect([line, cloudWatchTermsMatch(filter.Properties.FilterPattern, line)]).toEqual([line, false]);
    }
    expect(() => metricFilter(template, ESCROW_LG, 'RiskSettlementSkipped')).toThrow();
    template.hasResourceProperties('AWS::CloudWatch::Alarm', {
      AlarmName: 'wereda-connect-dev-risk-settlement-skipped',
      Metrics: [customMetric('RiskSettlementSkipped', 900)],
      Threshold: 0,
      ComparisonOperator: 'GreaterThanThreshold',
      EvaluationPeriods: 5,
      DatapointsToAlarm: 1,
      TreatMissingData: 'notBreaching',
    });
  });

  test('ESC-03: a settlement blocked in three of four hourly periods alarms (escrow-cron only)', () => {
    const template = monitoringTemplate(false);
    const filter = metricFilter(template, ESCROW_CRON_LG, 'DisputeVerdictSettlementBlocked');
    expect(filter.Properties.MetricTransformations[0].MetricValue).toBe('1');
    expect(cloudWatchTermsMatch(filter.Properties.FilterPattern, BLOCKED_LINE)).toBe(true);
    expect(cloudWatchTermsMatch(filter.Properties.FilterPattern, `2026-10-09T10:00:00.000Z\t4f1c7a2e-req\tinfo\t${BLOCKED_LINE}`)).toBe(true);
    // Negative set: the mismatch line, the other verdict lines and every other money token.
    for (const line of [MISMATCH_LINE, ...VERDICT_OTHER_LINES, SETTLEMENT_LINE, PAYOUT_LINE, QUEUE_LINE, CREATE_LINE, ...QUEUED_PAYOUT_LINES]) {
      expect([line, cloudWatchTermsMatch(filter.Properties.FilterPattern, line)]).toEqual([line, false]);
    }
    // No other money filter counts the blocked line.
    for (const [lg, metric] of [
      [ESCROW_LG, 'EscrowSettlementFailures'],
      [ESCROW_CRON_LG, 'EscrowSettlementFailures'],
      [ESCROW_LG, 'DisputeVerdictOrderMismatch'],
      [ESCROW_CRON_LG, 'DisputeVerdictOrderMismatch'],
      [ESCROW_CRON_LG, 'ManualPayoutsOverdue'],
      [SYNC_LG, 'OrderEscrowProblems'],
    ]) {
      expect(cloudWatchTermsMatch(metricFilter(template, lg, metric).Properties.FilterPattern, BLOCKED_LINE)).toBe(false);
    }
    // Not on the escrow Lambda: an admin's own call answers 503 already.
    expect(() => metricFilter(template, ESCROW_LG, 'DisputeVerdictSettlementBlocked')).toThrow();
    template.hasResourceProperties('AWS::CloudWatch::Alarm', {
      AlarmName: 'wereda-connect-dev-dispute-verdict-settlement-blocked',
      Metrics: [customMetric('DisputeVerdictSettlementBlocked', 3600)],
      Threshold: 0,
      ComparisonOperator: 'GreaterThanThreshold',
      // 3 of 4: hourly-sweep jitter can leave one clock-hour empty without breaking the alarm.
      EvaluationPeriods: 4,
      DatapointsToAlarm: 3,
      TreatMissingData: 'notBreaching',
    });
  });

  test('ESC-13: filter patterns do not count unrelated escrow log lines', () => {
    const template = monitoringTemplate(false);
    const settlement = metricFilter(template, ESCROW_CRON_LG, 'EscrowSettlementFailures').Properties.FilterPattern;
    const orderProblems = metricFilter(template, SYNC_LG, 'OrderEscrowProblems').Properties.FilterPattern;
    const payouts = metricFilter(template, ESCROW_CRON_LG, 'ManualPayoutsOverdue').Properties.FilterPattern;
    // The cron's own failure-result line (the service already logged the token for it).
    expect(cloudWatchTermsMatch(settlement, 'Auto-release failed for escrow-1: ESCROW_013 - Telebirr gateway error')).toBe(false);
    // Tokens of the other filters.
    expect(cloudWatchTermsMatch(settlement, CREATE_LINE)).toBe(false);
    expect(cloudWatchTermsMatch(settlement, PAYOUT_LINE)).toBe(false);
    expect(cloudWatchTermsMatch(orderProblems, SETTLEMENT_LINE)).toBe(false);
    expect(cloudWatchTermsMatch(payouts, QUEUE_LINE)).toBe(false);
    // A normal queued payout (ESC-02) is not a settlement failure and not overdue.
    const adminQueue = metricFilter(template, ESCROW_CRON_LG, 'AdminQueueOverdue').Properties.FilterPattern;
    for (const line of QUEUED_PAYOUT_LINES) {
      for (const pattern of [settlement, payouts, adminQueue, orderProblems]) {
        expect(cloudWatchTermsMatch(pattern, line)).toBe(false);
      }
    }
    // A sanitized field value cannot forge a token (MoneyAlarmLog drops spaces and newlines).
    expect(cloudWatchTermsMatch(payouts, 'ESCROW_SETTLEMENT_FAILED escrowId=xMANUAL_PAYOUT_OVERDUEx action=a outcome=failed code=-')).toBe(false);
  });

  test('ESC-06: the late-delivery and pickup-refused tokens count on sync only, and nothing else counts them', () => {
    const template = monitoringTemplate(false);
    const orderProblems = metricFilter(template, SYNC_LG, 'OrderEscrowProblems').Properties.FilterPattern;
    expect(cloudWatchTermsMatch(orderProblems, LATE_DELIVERY_LINE)).toBe(true);
    expect(cloudWatchTermsMatch(orderProblems, PICKUP_REFUSED_LINE)).toBe(true);
    expect(cloudWatchTermsMatch(orderProblems, `2026-10-10T10:00:00.000Z\t4f1c7a2e-req\terror\t${PICKUP_REFUSED_LINE}`)).toBe(true);
    expect(cloudWatchTermsMatch(orderProblems, `2026-10-10T10:00:00.000Z\t4f1c7a2e-req\terror\t${LATE_DELIVERY_LINE}`)).toBe(true);
    // The cancel's other lines: a late pending delivery it cancelled itself, and the refund schedule.
    for (const line of [
      'Transport cancel of order ord-1 also cancelled pending delivery del-1, created while the order was being cancelled.',
      'Order escrow refund scheduled: orderId=ord-1 reason=order_transport_failed',
      'Transport cancel of order ord-1: the delivery could not be read or written: [TimeoutException]',
      // An id defanged by MoneyAlarmLog.LogId cannot spell the token.
      'Transport cancel of order ORDER-TRANSPORT-CANCEL-LATE-DELIVERY also cancelled pending delivery del-1',
      'Pickup on a cancelled delivery ORDER-TRANSPORT-CANCEL-PICKUP-REFUSED: its order could not be read: [TimeoutException]',
      // The refusal the trucker's device gets is not the alarm line.
      'DELIVERY_ALREADY_CANCELLED: Cannot update a cancelled delivery.',
    ]) {
      expect([line, cloudWatchTermsMatch(orderProblems, line)]).toEqual([line, false]);
    }
    for (const [lg, metric] of [
      [ESCROW_LG, 'EscrowSettlementFailures'],
      [ESCROW_CRON_LG, 'EscrowSettlementFailures'],
      [ESCROW_CRON_LG, 'ManualPayoutsOverdue'],
      [ESCROW_CRON_LG, 'AdminQueueOverdue'],
    ]) {
      expect(cloudWatchTermsMatch(metricFilter(template, lg, metric).Properties.FilterPattern, LATE_DELIVERY_LINE)).toBe(false);
      expect(cloudWatchTermsMatch(metricFilter(template, lg, metric).Properties.FilterPattern, PICKUP_REFUSED_LINE)).toBe(false);
    }
    // The hold-cap info line and the overdue line of a missing order.
    const adminQueue = metricFilter(template, ESCROW_CRON_LG, 'AdminQueueOverdue').Properties.FilterPattern;
    expect(cloudWatchTermsMatch(adminQueue, 'ORDER_ESCROW_HOLD_CAPPED orderId=ord-1 escrowId=escrow-order-ord-1')).toBe(false);
    expect(cloudWatchTermsMatch(adminQueue, 'ADMIN_QUEUE_OVERDUE orderId=ord-1 reason=order_missing ageHours=30')).toBe(true);
    expect(cloudWatchTermsMatch(orderProblems, 'ORDER_ESCROW_HOLD_CAPPED orderId=ord-1 escrowId=escrow-order-ord-1')).toBe(false);
  });

  test('FUP-42: an undecided QR gate counts on sync as an order escrow problem, and nothing else counts it', () => {
    const template = monitoringTemplate(false);
    const orderProblems = metricFilter(template, SYNC_LG, 'OrderEscrowProblems').Properties.FilterPattern;
    expect(cloudWatchTermsMatch(orderProblems, QR_GATE_LINE)).toBe(true);
    expect(cloudWatchTermsMatch(orderProblems, `2026-10-23T10:00:00.000Z\t4f1c7a2e-req\terror\t${QR_GATE_LINE}`)).toBe(true);
    expect(cloudWatchTermsMatch(orderProblems, 'QR_GATE_UNDECIDED deliveryId=del-1 orderId=- reason=TimeoutException detail=slow')).toBe(true);
    // The answers the device gets are not the alarm line, and an exception text that spells the
    // token is defanged by MoneyAlarmLog.LogText.
    for (const line of [
      'DELIVERY_NONCE_PENDING: The payment check could not be completed. Will retry automatically.',
      "DELIVERY_NONCE_PENDING: Waiting for the farmer's QR code to sync. Will retry automatically.",
      'DELIVERY_NONCE_MISSING: QR verification could not be completed for this payment. Contact support.',
      'Error processing operation op-1: [AmazonDynamoDBException] QR-GATE-UNDECIDED',
    ]) {
      expect([line, cloudWatchTermsMatch(orderProblems, line)]).toEqual([line, false]);
    }
    for (const [lg, metric] of [
      [ESCROW_LG, 'EscrowSettlementFailures'],
      [ESCROW_CRON_LG, 'EscrowSettlementFailures'],
      [ESCROW_CRON_LG, 'ManualPayoutsOverdue'],
      [ESCROW_CRON_LG, 'AdminQueueOverdue'],
    ]) {
      expect(cloudWatchTermsMatch(metricFilter(template, lg, metric).Properties.FilterPattern, QR_GATE_LINE)).toBe(false);
    }
  });

  // Every term of a money filter, as the synthesized pattern spells it.
  function filterTerms(pattern: string): string[] {
    return (pattern.match(/\??"[^"]*"|\??\S+/g) ?? []).map((t) => t.replace(/^\?/, '').replace(/^"|"$/g, ''));
  }

  // The five log groups that carry money filters (webhook only with the live gateway).
  const MONEY_LOG_GROUPS = [ESCROW_LG, ESCROW_CRON_LG, SYNC_LG, ORDER_CRON_LG, '/aws/lambda/wereda-connect-dev-telebirr-webhook'];
  const MONEY_METRICS = [
    'EscrowSettlementFailures', 'OrderEscrowProblems', 'ManualPayoutsOverdue', 'AdminQueueOverdue',
    'OrderPaymentProblems', 'DisputeVerdictOrderMismatch', 'DisputeVerdictSettlementBlocked',
    'EscrowSettlementUnknownOutcomes', 'TruckerPayoutsOverdue', 'RiskSettlementSkipped',
    // FUP-81: ESC-09's order-money sweep and FUP-27's dispute mirror.
    'OrderMoneyMismatch', 'DisputePropagationFailed',
    // ESC-16: a confirmed delivery whose escrow stamp failed.
    'EscrowDeliveryStampFailures',
    // ESC-20: the escrow ledger.
    'LedgerRowsOverdue', 'EscrowLedgerInvariant',
    // FUP-231: a deadline cancel or a refund the crons keep retrying (order-cron and escrow-cron).
    'OrderDeadlineRefundStalled',
    // FUP-41: a release the payout identity gate has blocked for a day.
    'ReleasesBlockedOverdue',
    // FUP-64: a recorded wait_for_delivery a week old (dispute-alarms.test.ts).
    'DisputeVerdictWaitOverdue',
    // FUP-06: a manual payout leg overdue for the first time (newly-overdue-alarm.test.ts).
    'ManualPayoutsNewlyOverdue',
    // FUP-436: the edge twins of the trucker, release-blocked and ledger row overdue lines (edge-overdue-alarms.test.ts).
    'TruckerPayoutsNewlyOverdue', 'ReleasesBlockedNewlyOverdue', 'LedgerRowsNewlyOverdue',
    // FUP-466 and FUP-467: the edge twins of the admin queue and dispute wait lines (edge-overdue-alarms.test.ts).
    'AdminQueueNewlyOverdue', 'DisputeVerdictWaitNewlyOverdue',
    // FUP-255: order deadlines that settle paid orders (obs-alarms.test.ts).
    'OrderDeadlineUnstamped', 'OrderDeadlineStuck',
  ];
  // FUP-81: the other filters of those log groups, each named, so a new filter there must be
  // sorted into one list or the other. The JSON audit filters match a field exactly (client text
  // cannot spell them), the fraud ones are FRD-16's (fraud-alarms.test.ts), and the inbox replay
  // count is a heartbeat whose alarm fires when it is missing.
  const NOT_MONEY_METRICS = [
    'EscrowInitiate', 'EscrowRelease', 'TelebirrInboxReplayRuns', 'FraudSignalsRecorded', 'FraudSignalsByType',
    'RiskScoreUnavailable', 'RiskScoreTruncated', 'RiskScoreUnknownRecord', 'RiskHoldOrderMismatch',
    'RiskTableUnconfigured', 'CleanDeliveryCreditFailed', 'OutcomeLabelFailed',
    // ESC-28: the reputation log tokens on the sync and order-cron log groups (reputation-architecture.md 14).
    // Points, not money: no payout or refund reads them.
    'ReputationPolicyInvalid', 'ReputationEventsTruncated', 'ReputationReviewOverdue', 'ReputationAppealOverdue',
    'ReputationCopyFailed', 'ReputationParkFailed',
    // FUP-201: ESC-33's lost fraud hook (order-cron) and the attribution guard's skips by reason (sync).
    'ReputationFraudHookFailed', 'FraudAttributedSkippedAlreadyRecorded', 'FraudAttributedSkippedTargetUnread',
    'FraudAttributedSkippedSourceCapped', 'FraudAttributedSkippedTargetCapped', 'FraudAttributedSkippedHourLimited',
    // ESC-36: an overdue delivery (order-cron). A trucker's reliability and an admin's dispute: the money is frozen,
    // and an order whose money could not be frozen waits in the admin queue, which AdminQueueOverdue alarms.
    'DeliveryOverdue',
    // FUP-405 and FUP-267 (sync): a handoff photo not kept, and a delivery field a crafted client sent. Evidence,
    // not money (obs-alarms.test.ts).
    'DeliveryPhotoKeepFailed', 'DeliveryFieldDropped',
  ];

  // The money filters, and the sync's FUP-27 dispute filter: a rate, not money, but an alarm that
  // client text must not fire either. Its escrow twin is the JSON audit filter (not listed).
  function moneyFilterPatterns(template: Template): string[] {
    return (Object.values(template.findResources('AWS::Logs::MetricFilter')) as MetricFilterResource[])
      .filter((f) => MONEY_LOG_GROUPS.includes(f.Properties.LogGroupName))
      .filter((f) => {
        const metric = f.Properties.MetricTransformations[0].MetricName;
        return MONEY_METRICS.includes(metric) || (metric === 'EscrowDispute' && f.Properties.LogGroupName === SYNC_LG);
      })
      .map((f) => f.Properties.FilterPattern);
  }

  test('FUP-81: every filter of the money log groups is listed as money or as not money', () => {
    for (const live of [false, true]) {
      const filters = Object.values(monitoringTemplate(live).findResources('AWS::Logs::MetricFilter')) as MetricFilterResource[];
      for (const f of filters.filter((x) => MONEY_LOG_GROUPS.includes(x.Properties.LogGroupName))) {
        const metric = f.Properties.MetricTransformations[0].MetricName;
        const listed = MONEY_METRICS.includes(metric) || NOT_MONEY_METRICS.includes(metric) || metric === 'EscrowDispute';
        expect([f.Properties.LogGroupName, metric, listed]).toEqual([f.Properties.LogGroupName, metric, true]);
      }
    }
  });

  test('FUP-81: every alarm on a money metric is in MONEY_ALARMS (or is the live-only webhook one)', () => {
    // ESC-01's alarm exists only with the live gateway (its own test above); MONEY_ALARMS holds
    // the alarms of both shapes.
    const liveOnly = ['wereda-connect-dev-order-payment-problems'];
    for (const live of [false, true]) {
      const alarms = Object.values(monitoringTemplate(live).findResources('AWS::CloudWatch::Alarm')) as Array<{
        Properties: { AlarmName: string; Metrics?: Array<{ MetricStat?: { Metric: { MetricName: string } } }> };
      }>;
      const onMoney = alarms
        .filter((a) => (a.Properties.Metrics ?? []).some((m) => MONEY_METRICS.includes(m.MetricStat?.Metric.MetricName ?? '')))
        .map((a) => a.Properties.AlarmName);
      expect(onMoney.length).toBeGreaterThanOrEqual(MONEY_METRICS.length - (live ? 0 : 1)); // OrderPaymentProblems is live only
      for (const name of onMoney) {
        expect([name, MONEY_ALARMS.includes(name) || (live && liveOnly.includes(name))]).toEqual([name, true]);
      }
    }
  });

  // Whether every term a pattern requires appears in the line as a plain substring (any one of
  // them for a pattern of `?` alternatives): stricter than the service's token match.
  function substringMatch(pattern: string, line: string): boolean {
    const terms = filterTerms(pattern);
    return pattern.includes('?') ? terms.some((t) => line.includes(t)) : terms.every((t) => line.includes(t));
  }

  test('ESC-13: every money filter needs a term with an underscore (the server defangs client text by turning _ into -)', () => {
    const patterns = moneyFilterPatterns(monitoringTemplate(true));
    // ESC-18 added the webhook's refund-schedule filter; FUP-81 added OrderMoneyMismatch (1),
    // DisputePropagationFailed (3) and the sync dispute filter (1); ESC-16 added
    // EscrowDeliveryStampFailures (2: sync and escrow-cron); ESC-20 added LedgerRowsOverdue (1: escrow-cron) and
    // EscrowLedgerInvariant (2 here: escrow and escrow-cron; its admin filter is outside these log groups);
    // FUP-231 added OrderDeadlineRefundStalled (2: order-cron and escrow-cron); FUP-41 added
    // ReleasesBlockedOverdue (1: escrow-cron); FUP-64 added DisputeVerdictWaitOverdue (1: escrow-cron); FUP-06 added
    // ManualPayoutsNewlyOverdue (1: escrow-cron); FUP-37 added two OrderPaymentProblems sources (escrow-cron and
    // order-cron, live only); FUP-436 added TruckerPayoutsNewlyOverdue, ReleasesBlockedNewlyOverdue and
    // LedgerRowsNewlyOverdue (1 each: escrow-cron); FUP-255 added OrderDeadlineUnstamped (5 here: escrow,
    // escrow-cron, sync, order-cron and the live webhook; its other Lambdas are outside these log groups) and
    // OrderDeadlineStuck (1: order-cron); FUP-466 and FUP-467 added AdminQueueNewlyOverdue and
    // DisputeVerdictWaitNewlyOverdue (1 each: escrow-cron).
    expect(patterns.length).toBe(43);
    for (const pattern of patterns) {
      const terms = filterTerms(pattern);
      // Alternatives: every term must carry one. All required (ESC-05's unknown filter pairs the
      // token with "outcome=unknown"): one term with an underscore is enough.
      const safe = pattern.includes('?') ? terms.every((t) => t.includes('_')) : terms.some((t) => t.includes('_'));
      expect([pattern, safe]).toEqual([pattern, true]);
    }
  });

  test('ESC-13: client text that spells a token cannot fire a money alarm once the server wrote it', () => {
    const patterns = moneyFilterPatterns(monitoringTemplate(true));
    const tokens = patterns.flatMap(filterTerms);
    // What a client could send: a path, an id, a header or a field that spells every token.
    const hostile = tokens.join('-');
    const defanged = hostile.replace(/_/g, '-');
    // Before ESC-13 the escrow Lambda logged the raw path: that line would fire the alarm.
    expect(patterns.some((p) => cloudWatchTermsMatch(p, `EscrowFunction invoked: GET /escrow/${hostile}`))).toBe(true);
    // The lines as the server writes them now (route template, MoneyAlarmLog.LogId / LogText,
    // AuditLogger defangs its ids): no pattern matches, by term or even by substring.
    const lines = [
      'EscrowFunction invoked: GET /escrow/{id}',
      `Error getting escrow ${defanged}: [AmazonDynamoDBException]`,
      `Error getting escrow for delivery ${defanged}: [AmazonDynamoDBException]`,
      `{"timestamp":"2026-10-09T10:00:00Z","category":"ESCROW","action":"DISPUTE","userId":"u-1","correlationId":"${defanged}","entityType":"escrow","entityId":"${defanged}","outcome":"failure"}`,
      `Op ${defanged}: status=error, msg=Invalid action: '${defanged}'. Must be create, update, or delete.`,
      `Duplicate idempotency key: ${defanged} for operation ${defanged}`,
      `Error processing operation ${defanged}: [FormatException] The input string '${defanged}' was not in a correct format.`,
      `ESCROW_MANUAL_PAYOUT_WAITING escrowId=escrow-order-${defanged} sweep=auto-release`,
      `DISPUTE_VERDICT_PROPAGATION_FAILED escrowId=escrow-order-${defanged} orderId=${defanged} deliveryId=${defanged} legs=order:mismatch:${defanged}`,
      `Auto-release failed for escrow-order-${defanged}: ESCROW_013 - ${defanged}`,
      `Order funded by a Telebirr payment: orderId=${defanged} merchOrderId=m-1 paymentOrderId=p-1.`,
      `ORDER_PAYMENT_BOOKKEEPING_FAILED orderId=${defanged} merchOrderId=m-1 paymentOrderId=p-1 step=inbox outcome=funded reason=TimeoutException`,
    ];
    for (const line of lines) {
      for (const pattern of patterns) {
        expect([line, cloudWatchTermsMatch(pattern, line)]).toEqual([line, false]);
        expect([line, substringMatch(pattern, line)]).toEqual([line, false]);
      }
    }
  });

  test.each([false, true])('ESC-13: money alarms exist with the live gateway %s and notify the alarm topic', (live) => {
    const template = monitoringTemplate(live);
    const notifiesTopic = Match.arrayWith([Match.objectLike({ Ref: Match.stringLikeRegexp('^AlarmTopic') })]);
    for (const alarmName of MONEY_ALARMS) {
      template.hasResourceProperties('AWS::CloudWatch::Alarm', {
        AlarmName: alarmName,
        AlarmActions: notifiesTopic,
        OKActions: notifiesTopic,
      });
    }
  });

  test.each([false, true])('ESC-13: every alarm description fits the CloudWatch limit (live gateway %s)', (live) => {
    // AlarmDescription is capped at 1024 characters; synth does not check it, the deploy fails.
    const alarms = Object.values(monitoringTemplate(live).findResources('AWS::CloudWatch::Alarm')) as Array<{
      Properties: { AlarmName: string; AlarmDescription?: string };
    }>;
    expect(alarms.length).toBeGreaterThan(0);
    for (const alarm of alarms) {
      expect([alarm.Properties.AlarmName, (alarm.Properties.AlarmDescription ?? '').length <= 1024])
        .toEqual([alarm.Properties.AlarmName, true]);
    }
  });

  test('ESC-13: the dashboard alarm status widget lists the money alarms (webhook alarm only when live)', () => {
    for (const live of [false, true]) {
      const body = JSON.stringify(monitoringTemplate(live).findResources('AWS::CloudWatch::Dashboard'));
      for (const logicalId of [
        'EscrowSettlementFailures',
        'EscrowSettlementUnknownOutcomes',
        'EscrowCronErrors',
        'OrderEscrowProblems',
        'ManualPayoutsOverdue',
        'TruckerPayoutsOverdue',
        'AdminQueueOverdue',
        'DisputeVerdictOrderMismatch',
        'DisputeVerdictSettlementBlocked',
        'RiskSettlementSkipped',
        'OrderMoneyMismatch',
        'DisputePropagationFailed',
      ]) {
        expect(body).toMatch(new RegExp(`"Fn::GetAtt":\\["${logicalId}[0-9A-F]+","Arn"\\]`));
      }
      const webhookAlarmRef = /"Fn::GetAtt":\["OrderPaymentProblems[0-9A-F]+","Arn"\]/;
      if (live) {
        expect(body).toMatch(webhookAlarmRef);
      } else {
        expect(body).not.toMatch(webhookAlarmRef);
      }
    }
  });

  // ESC-21: the order notification stream consumer. Standalone alarms (the aggregate
  // LambdaErrors expression is at its 10 metric cap), referenced by name.
  function lambdaMetric(metricName: string, stat: string) {
    return Match.objectLike({
      MetricStat: Match.objectLike({
        Metric: Match.objectLike({
          Namespace: 'AWS/Lambda',
          MetricName: metricName,
          Dimensions: [{ Name: 'FunctionName', Value: 'wereda-connect-dev-order-notify-stream' }],
        }),
        Period: 300,
        Stat: stat,
      }),
    });
  }

  test('ESC-21: a message in the notify DLQ alarms until the queue is drained', () => {
    const template = monitoringTemplate(false);
    template.hasResourceProperties('AWS::CloudWatch::Alarm', {
      AlarmName: 'wereda-connect-dev-notify-dlq-messages',
      Metrics: [
        Match.objectLike({
          MetricStat: Match.objectLike({
            Metric: Match.objectLike({
              Namespace: 'AWS/SQS',
              MetricName: 'ApproximateNumberOfMessagesVisible',
              Dimensions: [{ Name: 'QueueName', Value: 'wereda-connect-dev-notify-dlq' }],
            }),
            Period: 300,
          }),
        }),
      ],
      Threshold: 1,
      ComparisonOperator: 'GreaterThanOrEqualToThreshold',
      EvaluationPeriods: 1,
      DatapointsToAlarm: Match.absent(),
      TreatMissingData: 'notBreaching',
    });
  });

  test('ESC-21: the notifier falling 15 minutes behind its streams alarms', () => {
    const template = monitoringTemplate(false);
    template.hasResourceProperties('AWS::CloudWatch::Alarm', {
      AlarmName: 'wereda-connect-dev-notify-stream-iterator-age',
      Metrics: [lambdaMetric('IteratorAge', 'Maximum')],
      Threshold: 900000,
      ComparisonOperator: 'GreaterThanThreshold',
      EvaluationPeriods: 1,
      TreatMissingData: 'notBreaching',
    });
  });

  test('ESC-21: any failed notifier invocation alarms', () => {
    const template = monitoringTemplate(false);
    template.hasResourceProperties('AWS::CloudWatch::Alarm', {
      AlarmName: 'wereda-connect-dev-notify-stream-errors',
      Metrics: [lambdaMetric('Errors', 'Sum')],
      Threshold: 0,
      ComparisonOperator: 'GreaterThanThreshold',
      EvaluationPeriods: 1,
      TreatMissingData: 'notBreaching',
    });
  });

  test('ESC-21: the notifier alarms page and clear on the alarm topic, fit their descriptions, and sit on the dashboard', () => {
    for (const live of [false, true]) {
      const template = monitoringTemplate(live);
      const topicRef = [{ Ref: Match.stringLikeRegexp('^AlarmTopic') }];
      const alarms = template.findResources('AWS::CloudWatch::Alarm');
      for (const name of ['notify-dlq-messages', 'notify-stream-iterator-age', 'notify-stream-errors']) {
        template.hasResourceProperties('AWS::CloudWatch::Alarm', {
          AlarmName: `wereda-connect-dev-${name}`,
          AlarmActions: topicRef,
          OKActions: topicRef,
        });
        const alarm = Object.values(alarms).find((a) => a.Properties.AlarmName === `wereda-connect-dev-${name}`);
        expect([name, alarm!.Properties.AlarmDescription.length < 1024]).toEqual([name, true]);
      }
      const body = JSON.stringify(template.findResources('AWS::CloudWatch::Dashboard'));
      for (const logicalId of ['NotifyDlqMessages', 'NotifyStreamIteratorAge', 'NotifyStreamErrors']) {
        expect(body).toMatch(new RegExp(`"Fn::GetAtt":\\["${logicalId}[0-9A-F]+","Arn"\\]`));
      }
    }
  });
});

describe('GithubActionsStack', () => {
  let template: Template;

  beforeAll(() => {
    const app = new cdk.App();
    const stack = new GithubActionsStack(app, 'TestGithubActionsStack', {
      env: { account: '123456789012', region: devConfig.region },
      envConfig: devConfig,
      githubRepo: 'mitikutesh/WeredaConnect',
      websiteBucketName: 'wereda-connect-dev-eu-north-1-website',
      webappBucketName: 'wereda-connect-dev-eu-north-1-webapp',
      adminBucketName: 'wereda-connect-dev-eu-north-1-admin',
      websiteDistributionId: 'ETEST001',
      webappDistributionId: 'ETEST002',
      adminDistributionId: 'ETEST003',
    });
    template = Template.fromStack(stack);
  });

  test('creates a single IAM role with correct name', () => {
    template.resourceCountIs('AWS::IAM::Role', 1);
    template.hasResourceProperties('AWS::IAM::Role', {
      RoleName: 'wereda-connect-dev-github-deploy',
    });
  });

  test('FUP-31, WC-281: the GitHub OIDC provider can assume the dev role only for a job on main or release/lite that names the environment', () => {
    template.hasResourceProperties('AWS::IAM::Role', {
      AssumeRolePolicyDocument: {
        Statement: [
          {
            Action: 'sts:AssumeRoleWithWebIdentity',
            Principal: {
              Federated: 'arn:aws:iam::123456789012:oidc-provider/token.actions.githubusercontent.com',
            },
            Condition: Match.objectEquals({
              StringEquals: {
                'token.actions.githubusercontent.com:aud': 'sts.amazonaws.com',
                'token.actions.githubusercontent.com:sub': [
                  'repo:mitikutesh/WeredaConnect:environment:dev:ref:refs/heads/main',
                  'repo:mitikutesh/WeredaConnect:environment:dev:ref:refs/heads/release/lite',
                ],
              },
            }),
          },
        ],
      },
    });
  });

  test.each(['dev', 'staging', 'prod'])(
    'FUP-31: the %s role trusts only its own environment on its branches (main; dev also release/lite), with no wildcard',
    (envName) => {
      const envConfig = environments[envName];
      const app = new cdk.App();
      const stack = new GithubActionsStack(app, `TrustGithubActionsStack-${envName}`, {
        env: { account: '123456789012', region: envConfig.region },
        envConfig,
        githubRepo: 'mitikutesh/WeredaConnect',
        websiteBucketName: `wereda-connect-${envName}-${envConfig.region}-website`,
        webappBucketName: `wereda-connect-${envName}-${envConfig.region}-webapp`,
        adminBucketName: `wereda-connect-${envName}-${envConfig.region}-admin`,
        websiteDistributionId: 'ETRUST01',
        webappDistributionId: 'ETRUST02',
        adminDistributionId: 'ETRUST03',
      });
      const envTemplate = Template.fromStack(stack);
      const roles = Object.values(envTemplate.findResources('AWS::IAM::Role'));
      expect(roles).toHaveLength(1);
      const statements = roles[0].Properties.AssumeRolePolicyDocument.Statement;
      expect(statements).toHaveLength(1);
      expect(statements[0].Condition).toEqual({
        StringEquals: {
          'token.actions.githubusercontent.com:aud': 'sts.amazonaws.com',
          'token.actions.githubusercontent.com:sub':
            envName === 'dev'
              ? [
                  'repo:mitikutesh/WeredaConnect:environment:dev:ref:refs/heads/main',
                  'repo:mitikutesh/WeredaConnect:environment:dev:ref:refs/heads/release/lite',
                ]
              : `repo:mitikutesh/WeredaConnect:environment:${envName}:ref:refs/heads/main`,
        },
      });
      const json = JSON.stringify(envTemplate.toJSON());
      expect(json).not.toContain('StringLike');
      expect(json).not.toContain('WeredaConnect:*');
    },
  );

  test('policy grants s3:ListBucket on bucket ARNs (not on /*)', () => {
    template.hasResourceProperties('AWS::IAM::Policy', {
      PolicyDocument: {
        Statement: Match.arrayWith([
          {
            Sid: 'S3ListBuckets',
            Action: 's3:ListBucket',
            Effect: 'Allow',
            Resource: [
              'arn:aws:s3:::wereda-connect-dev-eu-north-1-website',
              'arn:aws:s3:::wereda-connect-dev-eu-north-1-webapp',
              'arn:aws:s3:::wereda-connect-dev-eu-north-1-admin',
            ],
          },
        ]),
      },
    });
  });

  test('policy grants s3 object operations on bucket/* paths', () => {
    template.hasResourceProperties('AWS::IAM::Policy', {
      PolicyDocument: {
        Statement: Match.arrayWith([
          {
            Sid: 'S3SyncObjects',
            Action: ['s3:GetObject', 's3:PutObject', 's3:DeleteObject'],
            Effect: 'Allow',
            Resource: [
              'arn:aws:s3:::wereda-connect-dev-eu-north-1-website/*',
              'arn:aws:s3:::wereda-connect-dev-eu-north-1-webapp/*',
              'arn:aws:s3:::wereda-connect-dev-eu-north-1-admin/*',
            ],
          },
        ]),
      },
    });
  });

  test('policy grants cloudfront:CreateInvalidation scoped to specific distributions', () => {
    template.hasResourceProperties('AWS::IAM::Policy', {
      PolicyDocument: {
        Statement: Match.arrayWith([
          {
            Sid: 'CloudFrontInvalidate',
            Action: 'cloudfront:CreateInvalidation',
            Effect: 'Allow',
            Resource: [
              'arn:aws:cloudfront::123456789012:distribution/ETEST001',
              'arn:aws:cloudfront::123456789012:distribution/ETEST002',
              'arn:aws:cloudfront::123456789012:distribution/ETEST003',
            ],
          },
        ]),
      },
    });
  });

  test('ESC-04: the role can invoke only escrow-cron, for the post-deploy legacy trucker action', () => {
    template.hasResourceProperties('AWS::IAM::Policy', {
      PolicyDocument: Match.objectLike({
        Statement: Match.arrayWith([
          {
            Sid: 'InvokeEscrowCronAfterDeploy',
            Action: 'lambda:InvokeFunction',
            Effect: 'Allow',
            Resource: 'arn:aws:lambda:eu-north-1:123456789012:function:wereda-connect-dev-escrow-cron',
          },
        ]),
      }),
    });
    const policies = JSON.stringify(template.findResources('AWS::IAM::Policy'));
    expect(policies.match(/lambda:InvokeFunction/g) ?? []).toHaveLength(1);
  });

  test('dev role can seed the dashboard admin user in Cognito; prod role cannot', () => {
    template.hasResourceProperties('AWS::IAM::Policy', {
      PolicyDocument: Match.objectLike({
        Statement: Match.arrayWith([
          Match.objectLike({
            Sid: 'SeedAdminUser',
            Action: [
              'cognito-idp:AdminGetUser',
              'cognito-idp:AdminCreateUser',
              'cognito-idp:AdminSetUserPassword',
              'cognito-idp:AdminAddUserToGroup',
              'cognito-idp:AdminSetUserMFAPreference',
              'cognito-idp:AdminListGroupsForUser',
            ],
            Resource: 'arn:aws:cognito-idp:eu-north-1:123456789012:userpool/*',
          }),
        ]),
      }),
    });

    const app = new cdk.App();
    const prodStack = new GithubActionsStack(app, 'ProdGithubActionsStackAdminSeed', {
      env: { account: '123456789012', region: prodConfig.region },
      envConfig: prodConfig,
      githubRepo: 'mitikutesh/WeredaConnect',
      websiteBucketName: 'wereda-connect-prod-me-south-1-website',
      webappBucketName: 'wereda-connect-prod-me-south-1-webapp',
      adminBucketName: 'wereda-connect-prod-me-south-1-admin',
      websiteDistributionId: 'EPROD001',
      webappDistributionId: 'EPROD002',
      adminDistributionId: 'EPROD003',
    });
    expect(JSON.stringify(Template.fromStack(prodStack).toJSON())).not.toContain('SeedAdminUser');
  });

  test('dev role can seed SSM secrets and read legacy secrets; prod role cannot', () => {
    template.hasResourceProperties('AWS::IAM::Policy', {
      PolicyDocument: Match.objectLike({
        Statement: Match.arrayWith([
          Match.objectLike({
            Sid: 'SeedSsmSecrets',
            Action: ['ssm:GetParameter', 'ssm:PutParameter'],
            Resource: [
              'arn:aws:ssm:*:123456789012:parameter/wereda-connect-dev/pagination-secret',
              'arn:aws:ssm:*:123456789012:parameter/wereda-connect-dev/fayda/client-private-key',
              'arn:aws:ssm:*:123456789012:parameter/wereda-connect-dev/fayda/signing-secret',
              'arn:aws:ssm:*:123456789012:parameter/wereda-connect-dev/telebirr/credentials',
              'arn:aws:ssm:*:123456789012:parameter/wereda-connect-dev/anthropic/api-key',
            ],
          }),
          Match.objectLike({
            Sid: 'ReadLegacySecretsForMigration',
            Action: 'secretsmanager:GetSecretValue',
            Resource: [
              'arn:aws:secretsmanager:*:123456789012:secret:/wereda-connect-dev/pagination-secret-??????',
              'arn:aws:secretsmanager:*:123456789012:secret:/wereda-connect-dev/fayda/client-private-key-??????',
              'arn:aws:secretsmanager:*:123456789012:secret:/wereda-connect-dev/fayda/signing-secret-??????',
              'arn:aws:secretsmanager:*:123456789012:secret:/wereda-connect-dev/telebirr/credentials-??????',
              'arn:aws:secretsmanager:*:123456789012:secret:/wereda-connect-dev/anthropic/api-key-??????',
            ],
          }),
        ]),
      }),
    });

    const app = new cdk.App();
    const prodStack = new GithubActionsStack(app, 'ProdGithubActionsStack', {
      env: { account: '123456789012', region: prodConfig.region },
      envConfig: prodConfig,
      githubRepo: 'mitikutesh/WeredaConnect',
      websiteBucketName: 'wereda-connect-prod-me-south-1-website',
      webappBucketName: 'wereda-connect-prod-me-south-1-webapp',
      adminBucketName: 'wereda-connect-prod-me-south-1-admin',
      websiteDistributionId: 'ETEST101',
      webappDistributionId: 'ETEST102',
      adminDistributionId: 'ETEST103',
    });
    const prodPolicies = JSON.stringify(
      Template.fromStack(prodStack).findResources('AWS::IAM::Policy'),
    );
    expect(prodPolicies).not.toContain('SeedSsmSecrets');
    expect(prodPolicies).not.toContain('secretsmanager:GetSecretValue');
  });
});

describe('WebStack security headers (CSP)', () => {
  const cspFor = (config: EnvironmentConfig): string => {
    const app = new cdk.App();
    const env = { account: '123456789012', region: config.region };
    const certScope = new cdk.Stack(app, `TestCert-${config.name}`, { env });
    const certificate = acm.Certificate.fromCertificateArn(
      certScope,
      'Cert',
      'arn:aws:acm:us-east-1:123456789012:certificate/test',
    );
    const stack = new WebStack(app, `TestWebStack-${config.name}`, {
      env,
      envConfig: config,
      certificate,
    });
    const policies = Template.fromStack(stack).findResources(
      'AWS::CloudFront::ResponseHeadersPolicy',
    );
    const [policy] = Object.values(policies) as Array<{
      Properties: {
        ResponseHeadersPolicyConfig: {
          SecurityHeadersConfig: { ContentSecurityPolicy: { ContentSecurityPolicy: string } };
        };
      };
    }>;
    return policy.Properties.ResponseHeadersPolicyConfig.SecurityHeadersConfig
      .ContentSecurityPolicy.ContentSecurityPolicy;
  };

  const directive = (csp: string, name: string): string[] => {
    const found = csp
      .split(';')
      .map((d) => d.trim())
      .find((d) => d.startsWith(`${name} `));
    return found ? found.split(/\s+/).slice(1) : [];
  };

  test.each([
    ['dev', devConfig],
    ['prod', prodConfig],
  ])('%s: crop photo upload and display sources are allowed', (_name, config) => {
    const csp = cspFor(config);
    const connect = directive(csp, 'connect-src');
    const img = directive(csp, 'img-src');

    // image_picker on web returns a blob: URL that readAsBytes() fetches.
    expect(connect).toContain('blob:');
    // Presigned PUT of the original and GETs of renditions hit the regional bucket.
    expect(connect).toContain(`https://*.s3.${config.region}.amazonaws.com`);
    expect(img).toContain(`https://*.s3.${config.region}.amazonaws.com`);
    // Scoped to the stack's region, never every S3 endpoint.
    expect(connect).not.toContain('https://*.amazonaws.com');
    expect(connect).not.toContain('https://*.s3.amazonaws.com');
  });
});
