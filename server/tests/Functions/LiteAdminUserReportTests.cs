using System.Text.Json;
using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using Amazon.Lambda.APIGatewayEvents;
using Amazon.Lambda.TestUtilities;
using FluentAssertions;
using NSubstitute;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Functions;
using WeredaConnect.Server.Helpers;
using Xunit;

namespace WeredaConnect.Server.Tests.Functions;

/// <summary>
/// WC-281 (specs/contracts/lite-mode.md section 5): a report about a user sits in the same admin
/// queue as a listing report. It names no listing, so the queue reads no listing table for it.
/// </summary>
public class LiteAdminUserReportTests
{
    private readonly IAmazonDynamoDB _ddb = Substitute.For<IAmazonDynamoDB>();
    private readonly IListingReportRepository _reports = Substitute.For<IListingReportRepository>();

    [Fact]
    public async Task TheQueue_ShowsAUserReport_WithoutReadingAListing()
    {
        _ddb.QueryAsync(Arg.Any<QueryRequest>(), Arg.Any<CancellationToken>())
            .Returns(new QueryResponse { Items = new List<Dictionary<string, AttributeValue>>() });
        _reports.ListByStatusAsync("open", 50, null).Returns((new List<ListingReportRow>
        {
            new("buyer-9", "farmer-1", ListingReportRules.ListingUser, "buyer-9", "scam",
                ListingReportRules.StatusOpen, "2026-12-20T08:00:00.000Z", 1_800_000_000)
        }, (Dictionary<string, AttributeValue>?)null));
        var function = new AdminFunction(
            _ddb, "users-test", "", "", "", "", "transaction-audit-test", tripsTable: "trips-test", cropsTable: "crops-test")
        {
            ListingReportRepo = _reports
        };

        var response = await function.FunctionHandler(new APIGatewayProxyRequest
        {
            HttpMethod = "GET",
            Path = "/admin/listing-reports",
            RequestContext = new APIGatewayProxyRequest.ProxyRequestContext
            {
                Authorizer = new APIGatewayCustomAuthorizerContext { { "sub", "admin-1" }, { "cognito:groups", "admin" } }
            }
        }, new TestLambdaContext());

        response.StatusCode.Should().Be(200, response.Body);
        var body = JsonDocument.Parse(response.Body).RootElement;
        var report = body.GetProperty("reports")[0];
        report.GetProperty("listingType").GetString().Should().Be("user");
        report.GetProperty("ownerId").GetString().Should().Be("buyer-9");
        report.GetProperty("reporterId").GetString().Should().Be("farmer-1");
        body.GetProperty("listings")[0].GetProperty("found").GetBoolean().Should().BeFalse();
        await _ddb.DidNotReceive().QueryAsync(
            Arg.Is<QueryRequest>(q => q.TableName == "crops-test" || q.TableName == "trips-test"), Arg.Any<CancellationToken>());
    }
}
