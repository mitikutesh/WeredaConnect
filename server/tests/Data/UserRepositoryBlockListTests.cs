using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using FluentAssertions;
using NSubstitute;
using NSubstitute.ExceptionExtensions;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Helpers;
using WeredaConnect.Server.Models;
using Xunit;

namespace WeredaConnect.Server.Tests.Data;

/// <summary>
/// WC-281 (specs/contracts/lite-mode.md section 5): the block list on the users row. A string set,
/// added to and removed from atomically, capped by the write's own condition, and never touched by a
/// profile write.
/// </summary>
public class UserRepositoryBlockListTests
{
    private const string Table = "test-users";

    private readonly IAmazonDynamoDB _dynamo = Substitute.For<IAmazonDynamoDB>();
    private readonly UserRepository _repo;
    private UpdateItemRequest? _update;

    public UserRepositoryBlockListTests()
    {
        _dynamo.UpdateItemAsync(Arg.Do<UpdateItemRequest>(r => _update = r), Arg.Any<CancellationToken>())
            .Returns(new UpdateItemResponse());
        _repo = new UserRepository(_dynamo, Table);
    }

    [Fact]
    public async Task Block_AddsTheIdToTheSet_UnderTheCap()
    {
        var result = await _repo.BlockUserAsync("farmer-1", "buyer-1", 200);

        result.Should().Be(UserBlockResult.Blocked);
        _update!.TableName.Should().Be(Table);
        _update.Key["userId"].S.Should().Be("farmer-1");
        _update.UpdateExpression.Should().Be("ADD #blocked :one");
        _update.ExpressionAttributeNames["#blocked"].Should().Be("blockedUserIds");
        _update.ExpressionAttributeValues[":one"].SS.Should().Equal("buyer-1");
        _update.ExpressionAttributeValues[":max"].N.Should().Be("200");
        // A user already on a full list is not refused: blocking twice is the same block.
        _update.ConditionExpression.Should().Contain("size(#blocked) < :max").And.Contain("contains(#blocked, :id)");
    }

    [Fact]
    public async Task Block_OnAFullList_SaysSo()
    {
        _dynamo.UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>())
            .ThrowsAsync(new ConditionalCheckFailedException("full")
            {
                Item = new Dictionary<string, AttributeValue> { ["userId"] = new() { S = "farmer-1" } }
            });

        (await _repo.BlockUserAsync("farmer-1", "buyer-1", 200)).Should().Be(UserBlockResult.ListFull);
    }

    [Fact]
    public async Task Block_OnADeletingOrMissingAccount_WritesNothing()
    {
        _dynamo.UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>())
            .ThrowsAsync(new ConditionalCheckFailedException("gone"));
        (await _repo.BlockUserAsync("farmer-1", "buyer-1", 200)).Should().Be(UserBlockResult.AccountGone);

        _dynamo.UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>())
            .ThrowsAsync(new ConditionalCheckFailedException("deleting")
            {
                Item = new Dictionary<string, AttributeValue>
                {
                    ["userId"] = new() { S = "farmer-1" },
                    ["deletionState"] = new() { S = "in_progress" }
                }
            });
        (await _repo.BlockUserAsync("farmer-1", "buyer-1", 200)).Should().Be(UserBlockResult.AccountGone);
    }

    [Fact]
    public async Task Unblock_RemovesTheIdFromTheSet()
    {
        (await _repo.UnblockUserAsync("farmer-1", "buyer-1")).Should().BeTrue();

        _update!.UpdateExpression.Should().Be("DELETE #blocked :one");
        _update.ExpressionAttributeValues[":one"].SS.Should().Equal("buyer-1");
    }

    [Fact]
    public void TheRow_ReadsTheBlockList_AndARowWithoutOneIsEmpty()
    {
        var user = new UserDto
        {
            UserId = "farmer-1",
            PhoneNumber = "+251911000001",
            Role = "farmer",
            Woreda = "Adama",
            IsPhoneVerified = true,
            CreatedAt = "2026-01-01T00:00:00Z",
            UpdatedAt = "2026-01-01T00:00:00Z",
            Version = 1
        };
        var item = UserRepository.ToItem(user);

        UserRepository.FromItem(item).BlockedUserIds.Should().BeEmpty();
        // A profile write never carries the list: only the block write touches it.
        item.Should().NotContainKey("blockedUserIds");

        item["blockedUserIds"] = new AttributeValue { SS = ["buyer-1", "buyer-2"] };
        UserRepository.FromItem(item).BlockedUserIds.Should().BeEquivalentTo("buyer-1", "buyer-2");
    }

    [Fact]
    public async Task ContactCards_ReadPhoneAndBlockListInOneBatch_AndLeaveOutWhoHasNoPhone()
    {
        BatchGetItemRequest? sent = null;
        _dynamo.BatchGetItemAsync(Arg.Do<BatchGetItemRequest>(r => sent = r), Arg.Any<CancellationToken>())
            .Returns(new BatchGetItemResponse
            {
                Responses = new Dictionary<string, List<Dictionary<string, AttributeValue>>>
                {
                    [Table] = new()
                    {
                        new()
                        {
                            ["userId"] = new() { S = "farmer-1" },
                            ["phoneNumber"] = new() { S = "+251911000001" },
                            ["blockedUserIds"] = new() { SS = ["buyer-9"] }
                        },
                        new() { ["userId"] = new() { S = "buyer-1" }, ["phoneNumber"] = new() { S = "+251911000002" } },
                        new() { ["userId"] = new() { S = "buyer-2" } }
                    }
                },
                UnprocessedKeys = new Dictionary<string, KeysAndAttributes>()
            });

        var cards = await _repo.GetContactCardsAsync(new[] { "farmer-1", "buyer-1", "buyer-2", "gone" });

        cards.Keys.Should().BeEquivalentTo("farmer-1", "buyer-1");
        cards["farmer-1"].Phone.Should().Be("+251911000001");
        cards["farmer-1"].BlockedUserIds.Should().BeEquivalentTo("buyer-9");
        cards["buyer-1"].BlockedUserIds.Should().BeEmpty();
        sent!.RequestItems[Table].ProjectionExpression.Should().Be("userId, phoneNumber, blockedUserIds");
        await _dynamo.Received(1).BatchGetItemAsync(Arg.Any<BatchGetItemRequest>(), Arg.Any<CancellationToken>());
    }

    [Fact]
    public void AUserReport_IsParsedOnlyWhenAsked()
    {
        var data = new Dictionary<string, object> { ["listingType"] = "user", ["listingId"] = "buyer-1", ["reason"] = "scam" };

        ListingReportRules.Parse("user#buyer-1", data, out var refused).Should().NotBeEmpty();
        refused.Should().BeNull();

        ListingReportRules.Parse("user#buyer-1", data, out var input, allowUser: true).Should().BeEmpty();
        input!.ListingType.Should().Be("user");
        input.ListingId.Should().Be("buyer-1");
    }
}
