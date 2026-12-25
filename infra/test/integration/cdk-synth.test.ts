import * as cdk from 'aws-cdk-lib';
import { DatabaseStack } from '../../lib/stacks/database-stack';
import { ApiStack } from '../../lib/stacks/api-stack';
import { MonitoringStack } from '../../lib/stacks/monitoring-stack';
import { environments } from '../../lib/config/environments';
import { deployedDevConfig } from '../helpers/dev-config';

describe('CDK Integration Tests', () => {
  test('full stack wiring synthesizes without errors', () => {
    const app = new cdk.App();
    const envConfig = environments['dev'];
    const envProps = { account: '123456789012', region: envConfig.region };

    const dbStack = new DatabaseStack(app, 'IntegDb', {
      env: envProps,
      envConfig,
    });

    const apiStack = new ApiStack(app, 'IntegApi', {
      env: envProps,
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
    apiStack.addDependency(dbStack);

    const monitoringStack = new MonitoringStack(app, 'IntegMonitoring', {
      env: envProps,
      envConfig,
      apiUrl: apiStack.httpApiUrl,
      apiId: apiStack.httpApiId,
    });
    monitoringStack.addDependency(apiStack);

    const assembly = app.synth();
    expect(assembly.stacks.length).toBe(3);
  });

  // WC-281: the two tests around this one build dev with the Lite switches on (the baseline of
  // test/setup/full-dev-baseline.ts). This one is dev as release/lite deploys it: the Database and
  // API stacks only, because the CDK app builds no Monitoring stack while payments are off.
  test('the dev (Lite) stack wiring synthesizes without errors', () => {
    const envConfig = deployedDevConfig;
    expect(envConfig.paymentsEnabled).toBe(false);
    expect(envConfig.faydaEnabled).toBe(false);
    expect(envConfig.monitoringEnabled).toBe(false);

    const app = new cdk.App();
    const envProps = { account: '123456789012', region: envConfig.region };
    const dbStack = new DatabaseStack(app, 'LiteIntegDb', { env: envProps, envConfig });
    const apiStack = new ApiStack(app, 'LiteIntegApi', {
      env: envProps,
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
    apiStack.addDependency(dbStack);

    const assembly = app.synth();
    expect(assembly.stacks.length).toBe(2);
    const api = assembly.getStackByName(apiStack.stackName).template as {
      Resources: Record<string, { Type: string; Properties: Record<string, unknown> }>;
    };
    const lambdaNames = Object.values(api.Resources)
      .filter((r) => r.Type === 'AWS::Lambda::Function')
      .map((r) => String(r.Properties.FunctionName));
    expect(lambdaNames).toContain('wereda-connect-dev-sync');
    expect(lambdaNames.filter((n) => /escrow|telebirr|fayda/.test(n))).toEqual([]);
    // CloudFormation's limit is 500 resources a stack; Lite is well under the full stack's count.
    expect(Object.keys(api.Resources).length).toBeLessThan(470);
  });

  test('all environments can be instantiated', () => {
    for (const [name, envConfig] of Object.entries(environments)) {
      const app = new cdk.App();
      const envProps = { account: '123456789012', region: envConfig.region };

      const dbStack = new DatabaseStack(app, `${name}-Db`, {
        env: envProps,
        envConfig,
      });

      const apiStack = new ApiStack(app, `${name}-Api`, {
        env: envProps,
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

      new MonitoringStack(app, `${name}-Mon`, {
        env: envProps,
        envConfig,
        apiUrl: apiStack.httpApiUrl,
        apiId: apiStack.httpApiId,
      });

      const assembly = app.synth();
      expect(assembly.stacks.length).toBe(3);
    }
  });
});
