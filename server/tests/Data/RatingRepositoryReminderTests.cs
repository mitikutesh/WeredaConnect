using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using FluentAssertions;
using NSubstitute;
using WeredaConnect.Server.Data;
using Xunit;

namespace WeredaConnect.Server.Tests.Data;

/// <summary>
/// GCR-12: the rating reminder asks whether the order's rating of a ratee exists through the ratee index
/// (the order cron's Query grant), never a GetItem on the table: the time in the key condition, the rating id
/// as the filter, paged until it is found or the pages run out.
/// </summary>
public class RatingRepositoryReminderTests
{
    private const string Since = "2026-11-27T06:00:00.0000000Z";

    private readonly IAmazonDynamoDB _dynamoDb = Substitute.For<IAmazonDynamoDB>();
    private readonly RatingRepository _repo;
    private readonly List<QueryRequest> _queries = new();

    public RatingRepositoryReminderTests()
    {
        _repo = new RatingRepository(_dynamoDb, "ratings");
    }

    private static QueryResponse Page(bool found, bool more) => new()
    {
        Items = found
            ? new List<Dictionary<string, AttributeValue>> { new() { ["ratingId"] = new AttributeValue { S = "ord-1:farmer-1" } } }
            : new List<Dictionary<string, AttributeValue>>(),
        LastEvaluatedKey = more
            ? new Dictionary<string, AttributeValue> { ["ratingId"] = new AttributeValue { S = "other" } }
            : new Dictionary<string, AttributeValue>()
    };

    private void Serve(params QueryResponse[] pages)
    {
        // Each request is captured as sent (a copy of the page token, which the repository moves on).
        _dynamoDb.QueryAsync(Arg.Do<QueryRequest>(r => _queries.Add(new QueryRequest
        {
            IndexName = r.IndexName,
            KeyConditionExpression = r.KeyConditionExpression,
            FilterExpression = r.FilterExpression,
            ProjectionExpression = r.ProjectionExpression,
            ExpressionAttributeNames = r.ExpressionAttributeNames,
            ExpressionAttributeValues = r.ExpressionAttributeValues,
            ExclusiveStartKey = r.ExclusiveStartKey,
            TableName = r.TableName
        })), Arg.Any<CancellationToken>())
            .Returns(pages[0], pages.Skip(1).ToArray());
    }

    [Fact]
    public async Task HasRatingSince_QueriesTheRateeIndex_TimeInTheKey_IdAsTheFilter()
    {
        Serve(Page(found: true, more: false));

        var found = await _repo.HasRatingSinceAsync("farmer-1", "ord-1:farmer-1", Since);

        found.Should().BeTrue();
        var q = _queries.Should().ContainSingle().Subject;
        q.TableName.Should().Be("ratings");
        q.IndexName.Should().Be("RateeIdCreatedAtIndex");
        q.KeyConditionExpression.Should().Be("#ratee = :ratee AND #createdAt >= :since");
        q.FilterExpression.Should().Be("#id = :id");
        q.ProjectionExpression.Should().Be("#id");
        q.ExpressionAttributeNames.Should().Contain(new Dictionary<string, string>
        {
            ["#ratee"] = "rateeId",
            ["#createdAt"] = "createdAt",
            ["#id"] = "ratingId"
        });
        q.ExpressionAttributeValues[":ratee"].S.Should().Be("farmer-1");
        q.ExpressionAttributeValues[":since"].S.Should().Be(Since);
        q.ExpressionAttributeValues[":id"].S.Should().Be("ord-1:farmer-1");
        await _dynamoDb.DidNotReceive().GetItemAsync(Arg.Any<GetItemRequest>(), Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task HasRatingSince_PagesOnUntilItIsFound()
    {
        Serve(Page(found: false, more: true), Page(found: true, more: true));

        (await _repo.HasRatingSinceAsync("farmer-1", "ord-1:farmer-1", Since)).Should().BeTrue();

        _queries.Should().HaveCount(2, "a found rating ends the walk");
        _queries[0].ExclusiveStartKey.Should().BeNullOrEmpty();
        _queries[1].ExclusiveStartKey!["ratingId"].S.Should().Be("other");
    }

    [Fact]
    public async Task HasRatingSince_NoRatingOnAnyPage_IsFalse()
    {
        Serve(Page(found: false, more: true), Page(found: false, more: false));

        (await _repo.HasRatingSinceAsync("farmer-1", "ord-1:farmer-1", Since)).Should().BeFalse();

        _queries.Should().HaveCount(2);
    }
}
