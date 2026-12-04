using System.Text.Json;
using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using Amazon.Lambda.APIGatewayEvents;
using Amazon.Lambda.TestUtilities;
using Amazon.S3;
using Amazon.S3.Model;
using FluentAssertions;
using NSubstitute;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Functions;
using WeredaConnect.Server.Helpers;
using WeredaConnect.Server.Models;
using WeredaConnect.Server.Services;
using WeredaConnect.Server.Tests.Services;
using Xunit;

namespace WeredaConnect.Server.Tests.Functions;

/// <summary>
/// ESC-32: the admin reputation endpoints (reputation-api.md section 9): the admin group on every
/// route, the flag on every write, validation, the excuse and uphold decisions with their replay
/// and conflict answers, tag, untag, restrict and lift, the appeals queue, the audit row of every
/// applied action, the recompute of the aggregate and the refresh of the copied owner fields.
/// </summary>
public class AdminReputationTests
{
    private static readonly DateTime T0 = new(2026, 11, 7, 9, 0, 0, DateTimeKind.Utc);
    private const string UsersTable = "users";
    private const string AuditTable = "tx-audit";

    private readonly FakeReputationRepository _repo = new();
    private readonly ManualClock _clock = new(T0);
    private readonly IAmazonDynamoDB _dynamoDb = Substitute.For<IAmazonDynamoDB>();
    private readonly IAmazonS3 _s3 = Substitute.For<IAmazonS3>();
    private readonly IReputationCopyWriter _copies = Substitute.For<IReputationCopyWriter>();
    private readonly TestLambdaContext _ctx = new() { Logger = new TestLambdaLogger() };
    private readonly FakeConductStamps _stamps = new();
    private readonly List<PutItemRequest> _auditRows = new();
    private readonly List<(string User, OwnerReputationFields Fields)> _copied = new();

    /// <summary>FUP-199: how many of the next audit writes fail (a throttle), as the best-effort write after the commit can.</summary>
    private int _failingAuditWrites;

    public AdminReputationTests()
    {
        _repo.AddUser("farmer-1");
        _repo.AddUser("trucker-1", "trucker");
        _repo.AddUser("buyer-1", "buyer");
        _dynamoDb.PutItemAsync(Arg.Any<PutItemRequest>(), Arg.Any<CancellationToken>())
            .Returns(call => PutAuditRow(call.Arg<PutItemRequest>()));
        _dynamoDb.BatchGetItemAsync(Arg.Any<BatchGetItemRequest>(), Arg.Any<CancellationToken>())
            .Returns(new BatchGetItemResponse
            {
                Responses = new Dictionary<string, List<Dictionary<string, AttributeValue>>>
                {
                    [UsersTable] = new()
                    {
                        new()
                        {
                            ["userId"] = new() { S = "farmer-1" }, ["displayName"] = new() { S = "Abebe K." }, ["role"] = new() { S = "farmer" }
                        },
                        new()
                        {
                            ["userId"] = new() { S = "trucker-1" }, ["displayName"] = new() { S = "Kebede A." }, ["role"] = new() { S = "trucker" }
                        }
                    }
                },
                UnprocessedKeys = new Dictionary<string, KeysAndAttributes>()
            });
        _s3.GetPreSignedURL(Arg.Any<GetPreSignedUrlRequest>())
            .Returns(call => $"https://uploads.test/{call.Arg<GetPreSignedUrlRequest>().Key}?sig");
        _copies.RefreshOwnerRowsAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<OwnerReputationFields>())
            .Returns(call =>
            {
                _copied.Add((call.ArgAt<string>(0), call.ArgAt<OwnerReputationFields>(2)));
                return 1;
            });
    }

    /// <summary>
    /// The audit table as DynamoDB keeps it: a conditional put on an existing (transactionId, timestamp) is refused
    /// and writes nothing (FUP-199's once-only row); an unconditional one is appended.
    /// </summary>
    private Task<PutItemResponse> PutAuditRow(PutItemRequest request)
    {
        if (_failingAuditWrites > 0)
        {
            _failingAuditWrites--;
            return Task.FromException<PutItemResponse>(new ProvisionedThroughputExceededException("throttled"));
        }

        if (request.ConditionExpression == "attribute_not_exists(transactionId)"
            && _auditRows.Any(r => r.Item["transactionId"].S == request.Item["transactionId"].S
                                   && r.Item["timestamp"].S == request.Item["timestamp"].S))
        {
            return Task.FromException<PutItemResponse>(new ConditionalCheckFailedException("The conditional request failed"));
        }

        _auditRows.Add(request);
        return Task.FromResult(new PutItemResponse());
    }

    private ReputationService Service()
        => new(_repo, ReputationPolicySettings.Defaults, Substitute.For<IFraudDetectionService>(), _clock, _ => Task.CompletedTask, _copies);

    private AdminFunction Function(bool penalties = true)
        => new(_dynamoDb, UsersTable, transactionAuditTable: AuditTable)
        {
            ReputationPenaltiesEnabled = penalties,
            ReputationRepo = _repo,
            ReputationSvc = Service(),
            ConductStamps = _stamps,
            UploadsBucket = "uploads-bucket",
            DeliveryPhotoS3 = _s3,
            Clock = () => _clock.Now
        };

    private async Task Penalty(
        string user, string slot, DateTime at, string code = ReputationCodes.CancelledAfterAccept, string buyer = "buyer-1")
    {
        var before = _clock.Now;
        _clock.Now = at.AddSeconds(4);
        await Service().RecordAsync(new ReputationCandidate
        {
            UserId = user,
            EventId = slot,
            Code = code,
            Party = _repo.Users[user].Role,
            OrderId = slot[(slot.IndexOf('#') + 1)..],
            TripId = code == ReputationCodes.TripCancelledWithBookings ? slot[(slot.IndexOf('#') + 1)..] : null,
            BuyerId = buyer,
            OccurredAt = at,
            RequestWindow = TimeSpan.FromHours(24),
            Reachable = true
        }, timeoutPenaltiesOn: true, new TestLambdaLogger());
        _clock.Now = before;
        _copied.Clear();
    }

    private Task<bool> Appeal(string user, string slot, string text = "The road was closed.", string? photo = null)
        => _repo.TryAppealAsync(user, slot, text, photo, _clock.Now, _repo.Row(user, slot).AppealStatus == "review");

    private static string DecisionPath(string user, string slot) => $"/admin/users/{user}/reputation/events/{Uri.EscapeDataString(slot)}/decision";

    private static string Decision(string decision, string note = "Flood closed the road.", string? until = null, string? seen = null)
        => JsonSerializer.Serialize(new Dictionary<string, string?>
        {
            ["decision"] = decision,
            ["note"] = note,
            ["until"] = until,
            ["seenAppealTextAt"] = seen
        }
            .Where(p => p.Value != null).ToDictionary(p => p.Key, p => p.Value));

    /// <summary>What an admin page that just loaded the event would send back: when the party's text arrived.</summary>
    private string? SeenText(string user, string slot) => _repo.Row(user, slot).AppealTextAt;

    private static string Action(string action, string? reason = "Repeated complaints from three buyers.", DateTime? until = null)
        => JsonSerializer.Serialize(new Dictionary<string, string?>
        {
            ["action"] = action,
            ["reason"] = reason,
            ["until"] = until is { } u ? ReputationPolicy.Iso(u) : null
        }
            .Where(p => p.Value != null).ToDictionary(p => p.Key, p => p.Value));

    // ===== authorization and flags =====

    [Theory]
    [InlineData("GET", "/admin/users/farmer-1/reputation")]
    [InlineData("GET", "/admin/reputation/appeals")]
    [InlineData("POST", "/admin/users/farmer-1/reputation")]
    [InlineData("POST", "/admin/users/farmer-1/reputation/events/CANCEL%23o1/decision")]
    public async Task EveryRoute_NeedsTheAdminGroup_NotARoleClaim(string method, string path)
    {
        // A role claim alone passes the Lambda's general admin check; the reputation routes need the group.
        var roleOnly = Request(method, path, "{}", groups: null, role: "admin");
        await Error(roleOnly, 403, "ADMIN_001");

        foreach (var role in new[] { "farmer", "trucker", "buyer" })
        {
            await Error(Request(method, path, "{}", groups: null, role: role), 403, "ADMIN_001");
        }

        _repo.Committed.Should().BeEmpty();
        _auditRows.Should().BeEmpty();
    }

    [Fact]
    public async Task Writes_AreRefused_WhileThePenaltiesFlagIsOff_AndReadsStillWork()
    {
        await Penalty("farmer-1", "CANCEL#o1", T0.AddDays(-1));
        var committed = _repo.Committed.Count;

        await Error(Post(DecisionPath("farmer-1", "CANCEL#o1"), Decision("excuse")), 503, "REPUTATION_UNAVAILABLE", penalties: false);
        await Error(Post("/admin/users/farmer-1/reputation", Action("tag", until: T0.AddDays(10))), 503, "REPUTATION_UNAVAILABLE", penalties: false);
        await Error(Post("/admin/users/farmer-1/reputation", Action("restrict", until: T0.AddDays(10))), 503, "REPUTATION_UNAVAILABLE", penalties: false);
        _repo.Committed.Should().HaveCount(committed);
        _auditRows.Should().BeEmpty();

        var body = await Ok(Get("/admin/users/farmer-1/reputation"), penalties: false);
        body.GetProperty("reputation").GetProperty("activePoints").GetInt32().Should().Be(3);
        body.GetProperty("reputation").GetProperty("penaltiesEnabled").GetBoolean().Should().BeFalse();
        (await Ok(Get("/admin/reputation/appeals"), penalties: false)).GetProperty("appeals").GetArrayLength().Should().Be(0);
    }

    [Fact]
    public async Task EveryRoute_WithoutTheTable_Is503()
    {
        var fn = new AdminFunction(_dynamoDb, UsersTable) { ReputationEventsTable = null, ReputationPenaltiesEnabled = true };

        var response = await fn.FunctionHandler(Get("/admin/users/farmer-1/reputation"), _ctx);

        response.StatusCode.Should().Be(503, response.Body);
    }

    // ===== 9.1: the admin read =====

    [Fact]
    public async Task Read_ShowsEverything_PointsRestrictionsEventsBuyerAndAppeal()
    {
        await Penalty("farmer-1", "CANCEL#o1", T0.AddDays(-3), ReputationCodes.LateCancel);
        await Penalty("farmer-1", "CANCEL#o2", T0.AddDays(-2), ReputationCodes.LateCancel, "buyer-2");
        await Penalty("farmer-1", "CANCEL#o3", T0.AddDays(-1), ReputationCodes.LateCancel, "buyer-3");
        await Appeal("farmer-1", "CANCEL#o1", photo: "uploads/appeals/farmer-1/5b0c.webp");

        var body = await Ok(Get("/admin/users/farmer-1/reputation"));

        var reputation = body.GetProperty("reputation");
        reputation.GetProperty("activePoints").GetInt32().Should().Be(12);
        reputation.GetProperty("tier").GetString().Should().Be("restricted");
        reputation.GetProperty("restriction").GetProperty("cause").GetString().Should().Be("points");
        var restrictions = body.GetProperty("restrictions");
        restrictions.GetArrayLength().Should().Be(1);
        restrictions[0].GetProperty("status").GetString().Should().Be("active");
        restrictions[0].GetProperty("until").GetString().Should().NotBeNullOrEmpty();

        var events = body.GetProperty("events").EnumerateArray().ToList();
        events.Select(e => e.GetProperty("code").GetString()).Should()
            .Contain(new[] { "LATE_CANCEL", "RESTRICTION", "TIER_CHANGED" }, "an admin sees the system rows too")
            .And.NotContain("HEAL");
        var appealed = events.Single(e => e.GetProperty("eventId").GetString() == "CANCEL#o1");
        appealed.GetProperty("buyerId").GetString().Should().Be("buyer-1");
        appealed.GetProperty("basePoints").GetInt32().Should().Be(4);
        var appeal = appealed.GetProperty("appeal");
        appeal.GetProperty("status").GetString().Should().Be("pending");
        appeal.GetProperty("text").GetString().Should().Be("The road was closed.");
        appeal.GetProperty("hasPhoto").GetBoolean().Should().BeTrue();
        appeal.GetProperty("appealPhotoUrl").GetString().Should().Be("https://uploads.test/uploads/appeals/farmer-1/5b0c.webp?sig");
        _s3.Received().GetPreSignedURL(Arg.Is<GetPreSignedUrlRequest>(r =>
            r.Verb == HttpVerb.GET && r.BucketName == "uploads-bucket" && r.Expires == T0.AddSeconds(600)));
    }

    [Fact]
    public async Task Read_NeverSignsAPhotoKeyOutsideTheUsersAppealPrefix()
    {
        await Penalty("farmer-1", "CANCEL#o1", T0.AddDays(-1));
        _repo.Put(_repo.Row("farmer-1", "CANCEL#o1") with { AppealText = "x", AppealPhotoRef = "uploads/photos/other/secret.webp" });

        var body = await Ok(Get("/admin/users/farmer-1/reputation"));

        var appeal = body.GetProperty("events").EnumerateArray()
            .Single(e => e.GetProperty("eventId").GetString() == "CANCEL#o1").GetProperty("appeal");
        appeal.TryGetProperty("appealPhotoUrl", out _).Should().BeFalse();
        _s3.DidNotReceive().GetPreSignedURL(Arg.Any<GetPreSignedUrlRequest>());
    }

    [Fact]
    public async Task Read_PagesTheEvents_AndRefusesATokenOfAnotherUser()
    {
        for (var i = 1; i <= 5; i++)
        {
            await Penalty("farmer-1", $"REQUEST#o{i}", T0.AddDays(-i), ReputationCodes.DeclinedRequest, $"buyer-{i}");
        }

        var first = await Ok(Get("/admin/users/farmer-1/reputation", new() { ["limit"] = "2" }));
        first.GetProperty("events").GetArrayLength().Should().Be(2);
        var token = first.GetProperty("nextToken").GetString()!;

        var second = await Ok(Get("/admin/users/farmer-1/reputation", new() { ["limit"] = "2", ["nextToken"] = token }));
        second.GetProperty("events").EnumerateArray().Select(e => e.GetProperty("eventId").GetString())
            .Should().NotIntersectWith(first.GetProperty("events").EnumerateArray().Select(e => e.GetProperty("eventId").GetString()));

        await Error(Get("/admin/users/trucker-1/reputation", new() { ["nextToken"] = token }), 400, "REPUTATION_VALIDATION");
        await Error(Get("/admin/users/farmer-1/reputation", new() { ["limit"] = "0" }), 400, "REPUTATION_VALIDATION");
        await Error(Get("/admin/users/farmer-1/reputation", new() { ["limit"] = "101" }), 400, "REPUTATION_VALIDATION");
    }

    [Fact]
    public async Task Read_ABuyerHasNoEvents_AndAMissingOrDeletingUserIsNotFound()
    {
        var buyer = await Ok(Get("/admin/users/buyer-1/reputation"));
        buyer.GetProperty("reputation").GetProperty("role").GetString().Should().Be("buyer");
        buyer.GetProperty("events").GetArrayLength().Should().Be(0);

        await Error(Get("/admin/users/ghost/reputation"), 404, "REPUTATION_NOT_FOUND");
        _repo.Users["farmer-1"].DeletionState = "in_progress";
        await Error(Get("/admin/users/farmer-1/reputation"), 404, "REPUTATION_NOT_FOUND");
    }

    // ===== GCR-07: the verified figure on the admin read (reputation-api.md 1.12.0 section 9.1) =====

    /// <summary>Counted stamps for <paramref name="userId"/>, each settled <c>DaysAgo</c> before <see cref="T0"/>.</summary>
    private void Stamped(string userId, params (int Offered, int Earned, double DaysAgo)[] rows)
    {
        for (var i = 0; i < rows.Length; i++)
        {
            var (offered, earned, daysAgo) = rows[i];
            var at = T0 - TimeSpan.FromDays(daysAgo);
            _stamps.Rows[(userId, $"o-{i}")] = new ConductStamp
            {
                UserId = userId,
                OrderId = $"o-{i}",
                Party = _repo.Users[userId].Role,
                FarmerId = "farmer-1",
                TruckerId = "trucker-1",
                BuyerId = "buyer-1",
                Offered = offered,
                Earned = earned,
                Counted = true,
                OccurredAt = at,
                RecordedAt = at
            };
        }
    }

    [Fact]
    public async Task Read_CarriesTheVerifiedFigure_WhateverConductRewardsSays()
    {
        // 9 of 12 steps in the window; the 120 day old stamp is outside it.
        Stamped("farmer-1", (4, 3, 1), (4, 4, 20), (4, 2, 60), (4, 0, 120));

        var reputation = (await Ok(Get("/admin/users/farmer-1/reputation"), penalties: false)).GetProperty("reputation");

        reputation.GetProperty("verifiedPct").GetInt32().Should().Be(75);
        reputation.GetProperty("verifiedOrders90d").GetInt32().Should().Be(3);
        _stamps.CountedQueries.Should().ContainSingle()
            .Which.Should().Be(("farmer-1", T0 - ConductScoring.VerifiedWindow, ConductScoring.VerifiedReadCap));
    }

    [Fact]
    public async Task Read_BelowTheMinimum_HasTheCountButNoFigure()
    {
        Stamped("trucker-1", (4, 4, 1), (4, 4, 2));

        var reputation = (await Ok(Get("/admin/users/trucker-1/reputation"))).GetProperty("reputation");

        reputation.TryGetProperty("verifiedPct", out _).Should().BeFalse();
        reputation.GetProperty("verifiedOrders90d").GetInt32().Should().Be(2);
    }

    [Fact]
    public async Task Read_WhenTheStampsCannotBeRead_LeavesBothOut_AndStillAnswers()
    {
        await Penalty("farmer-1", "CANCEL#o1", T0.AddDays(-1), ReputationCodes.LateCancel);
        _stamps.ThrowOnCountedQuery = new ProvisionedThroughputExceededException("throttled");

        var body = await Ok(Get("/admin/users/farmer-1/reputation"));

        var reputation = body.GetProperty("reputation");
        reputation.TryGetProperty("verifiedPct", out _).Should().BeFalse();
        reputation.TryGetProperty("verifiedOrders90d", out _).Should().BeFalse();
        reputation.GetProperty("activePoints").GetInt32().Should().Be(4);
        body.GetProperty("events").GetArrayLength().Should().BeGreaterThan(0);
        ((TestLambdaLogger)_ctx.Logger).Buffer.ToString().Should().Contain(ReputationFunction.ConductReadFailedToken);
    }

    [Fact]
    public async Task AnAdminChange_AnswersWithTheVerifiedFigureToo()
    {
        Stamped("farmer-1", (2, 1, 1), (2, 2, 2), (2, 2, 3));

        var body = await Ok(Post("/admin/users/farmer-1/reputation", Action("tag", until: T0.AddDays(30))));

        body.GetProperty("reputation").GetProperty("verifiedPct").GetInt32().Should().Be(83);
        body.GetProperty("reputation").GetProperty("verifiedOrders90d").GetInt32().Should().Be(3);
    }

    [Fact]
    public async Task Read_WithoutTheStamps_IsAsBefore()
    {
        var fn = new AdminFunction(_dynamoDb, UsersTable, transactionAuditTable: AuditTable)
        {
            ReputationPenaltiesEnabled = true,
            ReputationRepo = _repo,
            ReputationSvc = Service(),
            Clock = () => _clock.Now
        };

        var response = await fn.FunctionHandler(Get("/admin/users/farmer-1/reputation"), _ctx);

        response.StatusCode.Should().Be(200, response.Body);
        var reputation = JsonDocument.Parse(response.Body).RootElement.GetProperty("reputation");
        reputation.TryGetProperty("verifiedPct", out _).Should().BeFalse();
        reputation.TryGetProperty("verifiedOrders90d", out _).Should().BeFalse();
    }

    // ===== 9.2: the appeals queue =====

    [Fact]
    public async Task Queue_ListsOpenAppealsOldestFirst_WithTheUserTheTextAndThePhoto()
    {
        await Penalty("farmer-1", "CANCEL#o1", T0.AddDays(-3));
        await Penalty("trucker-1", "TRIP_CANCEL#t9", T0.AddDays(-2), ReputationCodes.TripCancelledWithBookings);
        _clock.Now = T0.AddHours(1);
        await Appeal("trucker-1", "TRIP_CANCEL#t9", "The truck broke down.", "uploads/appeals/trucker-1/a1.jpg");
        _clock.Now = T0.AddHours(2);
        await Appeal("farmer-1", "CANCEL#o1");

        var body = await Ok(Get("/admin/reputation/appeals"));

        var appeals = body.GetProperty("appeals").EnumerateArray().ToList();
        appeals.Select(a => a.GetProperty("userId").GetString()).Should().Equal("trucker-1", "farmer-1");
        var first = appeals[0];
        first.GetProperty("displayName").GetString().Should().Be("Kebede A.");
        first.GetProperty("role").GetString().Should().Be("trucker");
        first.GetProperty("eventId").GetString().Should().Be("TRIP_CANCEL#t9");
        first.GetProperty("tripId").GetString().Should().Be("t9");
        first.TryGetProperty("orderId", out _).Should().BeFalse();
        first.GetProperty("appealStatus").GetString().Should().Be("pending");
        first.GetProperty("text").GetString().Should().Be("The truck broke down.");
        first.GetProperty("hasPhoto").GetBoolean().Should().BeTrue();
        first.GetProperty("appealPhotoUrl").GetString().Should().Contain("uploads/appeals/trucker-1/a1.jpg");
        appeals[1].GetProperty("hasPhoto").GetBoolean().Should().BeFalse();
        body.TryGetProperty("nextToken", out _).Should().BeFalse();
        // The queue is one index Query and one batch read of the users: never a Scan.
        await _dynamoDb.DidNotReceive().ScanAsync(Arg.Any<ScanRequest>(), Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task Queue_Pages_AndRefusesATokenOfTheOtherStatus()
    {
        for (var i = 1; i <= 3; i++)
        {
            await Penalty("farmer-1", $"CANCEL#o{i}", T0.AddDays(-i), buyer: $"buyer-{i}");
            _clock.Now = T0.AddMinutes(i);
            await Appeal("farmer-1", $"CANCEL#o{i}");
        }

        var first = await Ok(Get("/admin/reputation/appeals", new() { ["limit"] = "2" }));
        first.GetProperty("appeals").EnumerateArray().Select(a => a.GetProperty("eventId").GetString())
            .Should().Equal("CANCEL#o1", "CANCEL#o2");
        var token = first.GetProperty("nextToken").GetString()!;

        var second = await Ok(Get("/admin/reputation/appeals", new() { ["limit"] = "2", ["nextToken"] = token }));
        second.GetProperty("appeals").EnumerateArray().Select(a => a.GetProperty("eventId").GetString()).Should().Equal("CANCEL#o3");

        await Error(Get("/admin/reputation/appeals", new() { ["status"] = "review", ["nextToken"] = token }), 400, "REPUTATION_VALIDATION");
        await Error(Get("/admin/reputation/appeals", new() { ["status"] = "excused" }), 400, "REPUTATION_VALIDATION");
        await Error(Get("/admin/reputation/appeals", new() { ["nextToken"] = "garbage" }), 400, "REPUTATION_VALIDATION");
    }

    // ===== 9.3: decisions =====

    [Fact]
    public async Task Excuse_RemovesThePoints_ClosesTheAppeal_AuditsAndRefreshesTheCopies()
    {
        await Penalty("farmer-1", "CANCEL#o1", T0.AddDays(-3), ReputationCodes.LateCancel);
        await Penalty("farmer-1", "CANCEL#o2", T0.AddDays(-2), ReputationCodes.LateCancel, "buyer-2");
        await Appeal("farmer-1", "CANCEL#o1");
        _repo.Users["farmer-1"].Map!.Aggregate.Tier.Should().Be("low");

        var body = await Ok(Post(DecisionPath("farmer-1", "CANCEL#o1"), Decision("excuse")));

        body.GetProperty("alreadyDecided").GetBoolean().Should().BeFalse();
        var ev = body.GetProperty("event");
        ev.GetProperty("status").GetString().Should().Be("excused");
        ev.GetProperty("remainingPoints").GetInt32().Should().Be(0);
        ev.GetProperty("appeal").GetProperty("status").GetString().Should().Be("excused");
        ev.GetProperty("appeal").GetProperty("note").GetString().Should().Be("Flood closed the road.");
        ev.GetProperty("appeal").GetProperty("decidedBy").GetString().Should().Be("admin-1");
        body.GetProperty("reputation").GetProperty("activePoints").GetInt32().Should().Be(4);
        body.GetProperty("reputation").GetProperty("tier").GetString().Should().Be("warning");

        var row = _repo.Row("farmer-1", "CANCEL#o1");
        row.Status.Should().Be(ReputationStatuses.Excused);
        row.AppealStatus.Should().BeNull("the row leaves the appeals index");
        row.AppealedAt.Should().BeNull();
        row.DueDay.Should().BeNull();
        row.AppealDecision.Should().Be("excused");
        row.Version.Should().Be(2);
        // The aggregate is written in the same transaction, with the tier row and the heal marker.
        var write = _repo.Committed[^1];
        write.RowUpdates.Should().ContainSingle().Which.SeenVersion.Should().Be(1);
        write.Map.Aggregate.ActivePoints.Should().Be(4);
        write.NewSystemRows.Should().ContainSingle(r => r.Code == ReputationCodes.TierChanged && r.ToTier == "warning");
        write.HealAt.Should().NotBeNull();
        _copied.Should().ContainSingle().Which.Fields.Tier.Should().Be("warning");

        var audit = _auditRows.Should().ContainSingle().Subject;
        audit.TableName.Should().Be(AuditTable);
        audit.Item["action"].S.Should().Be("reputation_excused");
        audit.Item["entityType"].S.Should().Be("user");
        audit.Item["entityId"].S.Should().Be("farmer-1");
        audit.Item["actor"].S.Should().Be("admin-1");
        audit.Item["fromState"].S.Should().Be("tier=low;points=8");
        audit.Item["toState"].S.Should().Be("tier=warning;points=4");
        audit.Item["metadata"].S.Should().Be("event=CANCEL#o1;note=Flood closed the road.");
        audit.Item.Values.Should().NotContain(v => v.S != null && v.S.Contains("The road was closed."), "the appeal text is never audited");
    }

    [Fact]
    public async Task Excuse_WithoutAnAppeal_Works_AndTheSameDecisionAgainWritesNothing()
    {
        await Penalty("farmer-1", "CANCEL#o1", T0.AddDays(-1));

        await Ok(Post(DecisionPath("farmer-1", "CANCEL#o1"), Decision("excuse")));
        var committed = _repo.Committed.Count;

        var replay = await Ok(Post(DecisionPath("farmer-1", "CANCEL#o1"), Decision("excuse", "Another note.")));

        replay.GetProperty("alreadyDecided").GetBoolean().Should().BeTrue();
        replay.GetProperty("event").GetProperty("appeal").GetProperty("note").GetString().Should().Be("Flood closed the road.");
        _repo.Committed.Should().HaveCount(committed);
        _auditRows.Should().ContainSingle("a replay is not audited again");
        // The party cannot appeal an excused event.
        (await Appeal("farmer-1", "CANCEL#o1")).Should().BeFalse();
    }

    [Fact]
    public async Task Excuse_BelowTheLine_LiftsAPointsRestriction()
    {
        await Penalty("farmer-1", "CANCEL#o1", T0.AddDays(-3), ReputationCodes.LateCancel);
        await Penalty("farmer-1", "CANCEL#o2", T0.AddDays(-2), ReputationCodes.LateCancel, "buyer-2");
        await Penalty("farmer-1", "CANCEL#o3", T0.AddDays(-1), ReputationCodes.LateCancel, "buyer-3");
        _repo.Users["farmer-1"].Map!.Aggregate.Tier.Should().Be("restricted");

        var body = await Ok(Post(DecisionPath("farmer-1", "CANCEL#o3"), Decision("excuse")));

        body.GetProperty("reputation").GetProperty("tier").GetString().Should().Be("low");
        body.GetProperty("reputation").TryGetProperty("restriction", out _).Should().BeFalse();
        var restriction = _repo.RowsOf("farmer-1").Single(r => r.Code == ReputationCodes.Restriction);
        restriction.Status.Should().Be(ReputationStatuses.Lifted);
        restriction.LiftedBy.Should().Be("admin-1");
        restriction.DueDay.Should().BeNull();
    }

    [Fact]
    public async Task Uphold_ClosesAnOpenAppeal_KeepsThePoints_AndNeverReopens()
    {
        await Penalty("farmer-1", "CANCEL#o1", T0.AddDays(-1));
        await Appeal("farmer-1", "CANCEL#o1");

        var body = await Ok(Post(DecisionPath("farmer-1", "CANCEL#o1"),
            Decision("uphold", "The buyer confirmed the cancel.", seen: SeenText("farmer-1", "CANCEL#o1"))));

        body.GetProperty("event").GetProperty("status").GetString().Should().Be("active");
        body.GetProperty("event").GetProperty("appeal").GetProperty("status").GetString().Should().Be("upheld");
        body.GetProperty("event").GetProperty("appeal").GetProperty("canAppeal").GetBoolean().Should().BeFalse();
        body.GetProperty("reputation").GetProperty("activePoints").GetInt32().Should().Be(3);
        _repo.Row("farmer-1", "CANCEL#o1").AppealStatus.Should().BeNull();
        _auditRows.Should().ContainSingle().Which.Item["action"].S.Should().Be("reputation_upheld");
        _copied.Should().BeEmpty("no copied field changed");

        (await Ok(Post(DecisionPath("farmer-1", "CANCEL#o1"), Decision("uphold")))).GetProperty("alreadyDecided").GetBoolean().Should().BeTrue();
        await Error(Post(DecisionPath("farmer-1", "CANCEL#o1"), Decision("excuse")), 409, "REPUTATION_EVENT_DECIDED");
        // The party had their say: no second appeal.
        (await Appeal("farmer-1", "CANCEL#o1", "Second try.")).Should().BeFalse();
        _auditRows.Should().ContainSingle();
    }

    [Fact]
    public async Task Uphold_WithNoOpenAppeal_IsRefused_AndAnExcusedEventCannotBeUpheld()
    {
        await Penalty("farmer-1", "CANCEL#o1", T0.AddDays(-1));
        await Penalty("farmer-1", "CANCEL#o2", T0.AddDays(-1), buyer: "buyer-2");

        await Error(Post(DecisionPath("farmer-1", "CANCEL#o1"), Decision("uphold")), 409, "REPUTATION_APPEAL_CLOSED");

        await Ok(Post(DecisionPath("farmer-1", "CANCEL#o2"), Decision("excuse")));
        await Error(Post(DecisionPath("farmer-1", "CANCEL#o2"), Decision("uphold")), 409, "REPUTATION_EVENT_DECIDED");
    }

    [Fact]
    public async Task Uphold_OfAnOverdueReview_GivesTheRestrictionItsEnd_AndThePartyMayAppealOnce()
    {
        await Penalty("trucker-1", "OVERDUE#o1", T0.AddDays(-1), ReputationCodes.DeliveryOverdue);
        var review = _repo.Row("trucker-1", "OVERDUE#o1");
        review.AppealStatus.Should().Be("review");
        _repo.RowsOf("trucker-1").Single(r => r.Code == ReputationCodes.Restriction).Until.Should().BeNull();

        var body = await Ok(Post(DecisionPath("trucker-1", "OVERDUE#o1"), Decision("uphold", "No delivery was made.")));

        body.GetProperty("reputation").GetProperty("restriction").GetProperty("until").GetString()
            .Should().Be(ReputationPolicy.Iso(T0.AddDays(14)));
        var restriction = _repo.RowsOf("trucker-1").Single(r => r.Code == ReputationCodes.Restriction);
        restriction.Until.Should().Be(T0.AddDays(14));
        restriction.DueAt.Should().Be(ReputationPolicy.Iso(T0.AddDays(14)), "the daily job ends it");
        _auditRows.Should().ContainSingle().Which.Item["metadata"].S.Should().Be(
            $"event=OVERDUE#o1;note=No delivery was made.;restriction={restriction.EventId};restrictionUntil={ReputationPolicy.Iso(T0.AddDays(14))}");

        // Decided with no word from the party: they may still appeal once, and it is pending again.
        body.GetProperty("event").GetProperty("appeal").GetProperty("canAppeal").GetBoolean().Should().BeTrue();
        (await Appeal("trucker-1", "OVERDUE#o1", "The road was washed out.")).Should().BeTrue();
        _repo.Row("trucker-1", "OVERDUE#o1").AppealStatus.Should().Be("pending");

        var excused = await Ok(Post(DecisionPath("trucker-1", "OVERDUE#o1"), Decision("excuse", "Confirmed with the buyer.")));
        excused.GetProperty("alreadyDecided").GetBoolean().Should().BeFalse();
        excused.GetProperty("reputation").GetProperty("activePoints").GetInt32().Should().Be(0);
        _repo.RowsOf("trucker-1").Single(r => r.Code == ReputationCodes.Restriction).Status.Should().Be(ReputationStatuses.Lifted);
        (await Appeal("trucker-1", "OVERDUE#o1", "Again.")).Should().BeFalse("never a second appeal");
    }

    [Fact]
    public async Task Uphold_OfAnOverdueReview_TakesAnEndFromTheBody_WithinTheLimit()
    {
        await Penalty("trucker-1", "OVERDUE#o1", T0.AddDays(-1), ReputationCodes.DeliveryOverdue);

        await Error(Post(DecisionPath("trucker-1", "OVERDUE#o1"), Decision("uphold", until: ReputationPolicy.Iso(T0.AddDays(366)))),
            400, "REPUTATION_VALIDATION");
        await Error(Post(DecisionPath("trucker-1", "OVERDUE#o1"), Decision("uphold", until: ReputationPolicy.Iso(T0.AddDays(-1)))),
            400, "REPUTATION_VALIDATION");
        _repo.Row("trucker-1", "OVERDUE#o1").AppealStatus.Should().Be("review");

        await Ok(Post(DecisionPath("trucker-1", "OVERDUE#o1"), Decision("uphold", until: ReputationPolicy.Iso(T0.AddDays(30)))));

        _repo.RowsOf("trucker-1").Single(r => r.Code == ReputationCodes.Restriction).Until.Should().Be(T0.AddDays(30));
    }

    [Fact]
    public async Task Excuse_OfAnOverdueReview_LiftsItsRestriction()
    {
        await Penalty("trucker-1", "OVERDUE#o1", T0.AddDays(-1), ReputationCodes.DeliveryOverdue);

        var body = await Ok(Post(DecisionPath("trucker-1", "OVERDUE#o1"), Decision("excuse")));

        body.GetProperty("reputation").GetProperty("tier").GetString().Should().Be("good");
        _repo.RowsOf("trucker-1").Single(r => r.Code == ReputationCodes.Restriction).Status.Should().Be(ReputationStatuses.Lifted);
        _repo.Row("trucker-1", "OVERDUE#o1").AppealStatus.Should().BeNull();
    }

    [Fact]
    public async Task Decision_Validation_AndUnknownTargets()
    {
        await Penalty("farmer-1", "CANCEL#o1", T0.AddDays(-1));
        var path = DecisionPath("farmer-1", "CANCEL#o1");

        await Error(Post(path, "not json"), 400, "REPUTATION_VALIDATION");
        await Error(Post(path, Decision("forgive")), 400, "REPUTATION_VALIDATION");
        await Error(Post(path, Decision("excuse", "ok")), 400, "REPUTATION_VALIDATION");
        await Error(Post(path, Decision("excuse", new string('x', 501))), 400, "REPUTATION_VALIDATION");
        await Error(Post(path, Decision("excuse", until: ReputationPolicy.Iso(T0.AddDays(5)))), 400, "REPUTATION_VALIDATION");
        await Error(Post(path, Decision("uphold", until: "next week")), 400, "REPUTATION_VALIDATION");
        await Error(Post(DecisionPath("farmer-1", "CANCEL#missing"), Decision("excuse")), 404, "REPUTATION_EVENT_NOT_FOUND");
        await Error(Post(DecisionPath("ghost", "CANCEL#o1"), Decision("excuse")), 404, "REPUTATION_NOT_FOUND");
        // A system row is not an event an admin decides.
        var tierRow = _repo.RowsOf("farmer-1").First(r => r.Code == ReputationCodes.TierChanged).EventId;
        await Error(Post(DecisionPath("farmer-1", tierRow), Decision("excuse")), 404, "REPUTATION_EVENT_NOT_FOUND");
        _auditRows.Should().BeEmpty();
    }

    [Fact]
    public async Task Excuse_OfAnExpiredEvent_IsRefused()
    {
        await Penalty("farmer-1", "CANCEL#o1", T0.AddDays(-91));

        await Error(Post(DecisionPath("farmer-1", "CANCEL#o1"), Decision("excuse")), 409, "REPUTATION_APPEAL_CLOSED");
    }

    [Fact]
    public async Task TwoAdmins_DecidingTheSameEvent_ApplyItOnce()
    {
        await Penalty("farmer-1", "CANCEL#o1", T0.AddDays(-1));
        await Appeal("farmer-1", "CANCEL#o1");
        // The other admin's uphold commits between this request's read and its write.
        _repo.BeforeCommit = async _ =>
        {
            var other = await Service().DecideAsync(
                "farmer-1", "CANCEL#o1", "uphold", "Other admin.", null, "admin-2", new TestLambdaLogger(), SeenText("farmer-1", "CANCEL#o1"));
            other.Outcome.Should().Be(ReputationAdminOutcome.Applied);
        };

        // This request loses its condition, reads again and finds the event decided the other way.
        await Error(Post(DecisionPath("farmer-1", "CANCEL#o1"), Decision("excuse")), 409, "REPUTATION_EVENT_DECIDED");

        var row = _repo.Row("farmer-1", "CANCEL#o1");
        row.AppealDecision.Should().Be("upheld");
        row.DecidedBy.Should().Be("admin-2");
        row.Status.Should().Be(ReputationStatuses.Active);
        _auditRows.Should().BeEmpty("the losing request applied nothing");
    }

    [Fact]
    public async Task AnUphold_FromAStalePage_IsRefused_AndTheAppealStaysOpen()
    {
        // The admin's page shows a review with no text. The trucker then sends their one appeal.
        await Penalty("trucker-1", "OVERDUE#o1", T0.AddDays(-1), ReputationCodes.DeliveryOverdue);
        var page = await Ok(Get("/admin/reputation/appeals", new() { ["status"] = "review" }));
        page.GetProperty("appeals")[0].TryGetProperty("appealTextAt", out _).Should().BeFalse("the page showed no text");
        _clock.Now = T0.AddMinutes(5);
        (await Appeal("trucker-1", "OVERDUE#o1", "The bridge was closed.")).Should().BeTrue();
        var committed = _repo.Committed.Count;

        // Uphold on the stale page: it sends what it showed (no text).
        await Error(Post(DecisionPath("trucker-1", "OVERDUE#o1"), Decision("uphold")), 409, "REPUTATION_APPEAL_CHANGED");

        var row = _repo.Row("trucker-1", "OVERDUE#o1");
        row.AppealStatus.Should().Be("review", "the appeal is still open");
        row.AppealDecision.Should().BeNull();
        _repo.Committed.Should().HaveCount(committed, "nothing was written, and the refusal is not retried");
        _auditRows.Should().BeEmpty();
        _repo.RowsOf("trucker-1").Single(r => r.Code == ReputationCodes.Restriction).Until.Should().BeNull();

        // A value the page never got (an older text time) is refused the same way.
        await Error(Post(DecisionPath("trucker-1", "OVERDUE#o1"), Decision("uphold", seen: ReputationPolicy.Iso(T0))),
            409, "REPUTATION_APPEAL_CHANGED");

        // After a reload the page shows the text and sends its time: the uphold goes through.
        var reloaded = await Ok(Get("/admin/reputation/appeals", new() { ["status"] = "review" }));
        var seen = reloaded.GetProperty("appeals")[0].GetProperty("appealTextAt").GetString();
        seen.Should().Be(ReputationPolicy.Iso(T0.AddMinutes(5)));
        var body = await Ok(Post(DecisionPath("trucker-1", "OVERDUE#o1"), Decision("uphold", seen: seen)));
        body.GetProperty("event").GetProperty("appeal").GetProperty("status").GetString().Should().Be("upheld");
        body.GetProperty("event").GetProperty("appeal").GetProperty("textAt").GetString().Should().Be(seen);
    }

    [Fact]
    public async Task AnUphold_IsRefused_WhenTheTextArrivesBetweenTheServersReadAndItsWrite()
    {
        await Penalty("trucker-1", "OVERDUE#o1", T0.AddDays(-1), ReputationCodes.DeliveryOverdue);
        // The party's text lands on the review row after the server's read. It moves no version.
        _repo.BeforeCommit = async _ => (await Appeal("trucker-1", "OVERDUE#o1", "The bridge was closed.")).Should().BeTrue();

        // The write loses its condition; the next read finds a text the admin never saw.
        await Error(Post(DecisionPath("trucker-1", "OVERDUE#o1"), Decision("uphold")), 409, "REPUTATION_APPEAL_CHANGED");

        var row = _repo.Row("trucker-1", "OVERDUE#o1");
        row.AppealText.Should().Be("The bridge was closed.");
        row.AppealStatus.Should().Be("review");
        row.AppealDecision.Should().BeNull();
        _auditRows.Should().BeEmpty();
    }

    [Fact]
    public async Task AnExcuse_IsNotGuarded_ItOnlyHelpsTheParty()
    {
        await Penalty("farmer-1", "CANCEL#o1", T0.AddDays(-1));
        await Appeal("farmer-1", "CANCEL#o1");

        // No seenAppealTextAt at all: the excuse still goes through.
        var body = await Ok(Post(DecisionPath("farmer-1", "CANCEL#o1"), Decision("excuse")));

        body.GetProperty("event").GetProperty("status").GetString().Should().Be("excused");
        await Error(Post(DecisionPath("farmer-1", "CANCEL#o1"), Decision("uphold", seen: new string('x', 41))), 400, "REPUTATION_VALIDATION");
    }

    [Fact]
    public async Task AnUntilOnAnUpholdOfAnotherEvent_IsIgnored_AndNotAudited()
    {
        await Penalty("farmer-1", "CANCEL#o1", T0.AddDays(-1));
        await Appeal("farmer-1", "CANCEL#o1");

        await Ok(Post(DecisionPath("farmer-1", "CANCEL#o1"),
            Decision("uphold", "The buyer confirmed the cancel.", ReputationPolicy.Iso(T0.AddDays(30)), SeenText("farmer-1", "CANCEL#o1"))));

        _auditRows.Should().ContainSingle().Which.Item["metadata"].S
            .Should().Be("event=CANCEL#o1;note=The buyer confirmed the cancel.", "an end that applied to nothing is not recorded");
    }

    // ===== 9.4: tag, untag, restrict, lift =====

    [Fact]
    public async Task Tag_ShowsLowReputation_WhateverThePoints_AndIsAudited()
    {
        var body = await Ok(Post("/admin/users/farmer-1/reputation", Action("tag", until: T0.AddDays(30))));

        body.GetProperty("alreadyApplied").GetBoolean().Should().BeFalse();
        var reputation = body.GetProperty("reputation");
        reputation.GetProperty("tier").GetString().Should().Be("low");
        reputation.GetProperty("activePoints").GetInt32().Should().Be(0);
        var tag = reputation.GetProperty("override");
        tag.GetProperty("tag").GetString().Should().Be("low");
        tag.GetProperty("until").GetString().Should().Be(ReputationPolicy.Iso(T0.AddDays(30)));
        tag.GetProperty("by").GetString().Should().Be("admin-1");

        var row = _repo.RowsOf("farmer-1").Single(r => r.Code == ReputationCodes.AdminTag);
        row.EventId.Should().StartWith("OVERRIDE#");
        row.Reason.Should().Be("Repeated complaints from three buyers.");
        row.DueAt.Should().Be(ReputationPolicy.Iso(T0.AddDays(30)));
        _repo.Users["farmer-1"].Map!.Aggregate.Tier.Should().Be("low");
        _copied.Should().ContainSingle().Which.Fields.Tier.Should().Be("low");

        var audit = _auditRows.Should().ContainSingle().Subject;
        audit.Item["action"].S.Should().Be("reputation_tagged");
        audit.Item["fromState"].S.Should().Be("tier=good;points=0");
        audit.Item["toState"].S.Should().Be("tier=low;points=0");
        audit.Item["metadata"].S.Should().Be(
            $"reason=Repeated complaints from three buyers.;until={ReputationPolicy.Iso(T0.AddDays(30))};tag=low;override={row.EventId}");
    }

    [Fact]
    public async Task TheSameTagAgain_WritesNothing_AndANewOneReplacesTheOld()
    {
        await Ok(Post("/admin/users/farmer-1/reputation", Action("tag", until: T0.AddDays(30))));
        var committed = _repo.Committed.Count;

        var replay = await Ok(Post("/admin/users/farmer-1/reputation", Action("tag", until: T0.AddDays(30))));
        replay.GetProperty("alreadyApplied").GetBoolean().Should().BeTrue();
        _repo.Committed.Should().HaveCount(committed);
        _auditRows.Should().ContainSingle();

        _clock.Now = T0.AddMinutes(1);
        var untag = await Ok(Post("/admin/users/farmer-1/reputation", Action("untag", "Cleared after a call with the farmer.", T0.AddDays(20))));

        untag.GetProperty("reputation").GetProperty("tier").GetString().Should().Be("good");
        untag.GetProperty("reputation").GetProperty("override").GetProperty("tag").GetString().Should().Be("clear");
        _repo.RowsOf("farmer-1").Single(r => r.Code == ReputationCodes.AdminTag).Status.Should().Be(ReputationStatuses.Replaced);
        _repo.RowsOf("farmer-1").Single(r => r.Code == ReputationCodes.AdminUntag).Status.Should().Be(ReputationStatuses.Active);
        _auditRows.Select(a => a.Item["action"].S).Should().Equal("reputation_tagged", "reputation_untagged");
        // The tier and points are the same before and after an untag here: the audit names what changed.
        var tagRow = _repo.RowsOf("farmer-1").Single(r => r.Code == ReputationCodes.AdminTag);
        var untagRow = _repo.RowsOf("farmer-1").Single(r => r.Code == ReputationCodes.AdminUntag);
        _auditRows[1].Item["metadata"].S.Should().Be(
            $"reason=Cleared after a call with the farmer.;until={ReputationPolicy.Iso(T0.AddDays(20))};tag=clear;override={untagRow.EventId};replaced={tagRow.EventId}");
    }

    [Fact]
    public async Task Untag_HidesTheComputedTag()
    {
        await Penalty("farmer-1", "CANCEL#o1", T0.AddDays(-3), ReputationCodes.LateCancel);
        await Penalty("farmer-1", "CANCEL#o2", T0.AddDays(-2), ReputationCodes.LateCancel, "buyer-2");

        var body = await Ok(Post("/admin/users/farmer-1/reputation", Action("untag", until: T0.AddDays(10))));

        body.GetProperty("reputation").GetProperty("activePoints").GetInt32().Should().Be(8);
        body.GetProperty("reputation").GetProperty("tier").GetString().Should().Be("warning");
    }

    [Fact]
    public async Task Restrict_ThenLift_WritesTheRows_AndBothAreAudited()
    {
        var restricted = await Ok(Post("/admin/users/trucker-1/reputation", Action("restrict", until: T0.AddDays(60))));

        restricted.GetProperty("reputation").GetProperty("tier").GetString().Should().Be("restricted");
        var restriction = restricted.GetProperty("reputation").GetProperty("restriction");
        restriction.GetProperty("cause").GetString().Should().Be("admin");
        restriction.GetProperty("until").GetString().Should().Be(ReputationPolicy.Iso(T0.AddDays(60)));
        var row = _repo.RowsOf("trucker-1").Single(r => r.Code == ReputationCodes.Restriction);
        row.By.Should().Be("admin-1");
        row.Reason.Should().Be("Repeated complaints from three buyers.");
        _copied.Should().ContainSingle().Which.Fields.Tier.Should().Be("restricted");

        // The same request again writes nothing; a different one is refused until a lift.
        (await Ok(Post("/admin/users/trucker-1/reputation", Action("restrict", until: T0.AddDays(60)))))
            .GetProperty("alreadyApplied").GetBoolean().Should().BeTrue();
        await Error(Post("/admin/users/trucker-1/reputation", Action("restrict", until: T0.AddDays(90))), 409, "REPUTATION_ALREADY_RESTRICTED");

        _clock.Now = T0.AddHours(1);
        var lifted = await Ok(Post("/admin/users/trucker-1/reputation", Action("lift", "The buyers withdrew their complaints.")));

        lifted.GetProperty("reputation").GetProperty("tier").GetString().Should().Be("good");
        lifted.GetProperty("reputation").TryGetProperty("restriction", out _).Should().BeFalse();
        var after = _repo.RowsOf("trucker-1").Single(r => r.Code == ReputationCodes.Restriction);
        after.Status.Should().Be(ReputationStatuses.Lifted);
        after.LiftedAt.Should().Be(ReputationPolicy.Iso(T0.AddHours(1)));
        after.LiftedBy.Should().Be("admin-1");
        _auditRows.Select(a => a.Item["action"].S).Should().Equal("reputation_restricted", "reputation_lifted");
        _auditRows[1].Item["fromState"].S.Should().Be("tier=restricted;points=0");
        _auditRows[1].Item["toState"].S.Should().Be("tier=good;points=0");
        _auditRows[0].Item["metadata"].S.Should().Be(
            $"reason=Repeated complaints from three buyers.;until={ReputationPolicy.Iso(T0.AddDays(60))};restriction={after.EventId}");
        _auditRows[1].Item["metadata"].S.Should().Be(
            $"reason=The buyers withdrew their complaints.;lifted={after.EventId};cause=admin;was={ReputationPolicy.Iso(T0.AddDays(60))}");

        await Error(Post("/admin/users/trucker-1/reputation", Action("lift")), 409, "REPUTATION_NOT_RESTRICTED");
    }

    [Fact]
    public async Task Lift_EndsAPointsRestrictionToo()
    {
        await Penalty("farmer-1", "CANCEL#o1", T0.AddDays(-3), ReputationCodes.LateCancel);
        await Penalty("farmer-1", "CANCEL#o2", T0.AddDays(-2), ReputationCodes.LateCancel, "buyer-2");
        await Penalty("farmer-1", "CANCEL#o3", T0.AddDays(-1), ReputationCodes.LateCancel, "buyer-3");

        var body = await Ok(Post("/admin/users/farmer-1/reputation", Action("lift")));

        body.GetProperty("reputation").GetProperty("tier").GetString().Should().Be("low", "the points stay");
        body.GetProperty("reputation").GetProperty("activePoints").GetInt32().Should().Be(12);
        var lifted = _repo.RowsOf("farmer-1").Single(r => r.Code == ReputationCodes.Restriction);
        _auditRows.Should().ContainSingle().Which.Item["metadata"].S.Should().Be(
            $"reason=Repeated complaints from three buyers.;lifted={lifted.EventId};cause=points;was={ReputationPolicy.Iso(lifted.Until!.Value)}");
    }

    [Fact]
    public async Task Action_Validation()
    {
        const string path = "/admin/users/farmer-1/reputation";

        await Error(Post(path, "{"), 400, "REPUTATION_VALIDATION");
        await Error(Post(path, Action("ban", until: T0.AddDays(1))), 400, "REPUTATION_VALIDATION");
        await Error(Post(path, Action("tag", "no", T0.AddDays(1))), 400, "REPUTATION_VALIDATION");
        await Error(Post(path, Action("tag", null, T0.AddDays(1))), 400, "REPUTATION_VALIDATION");
        await Error(Post(path, Action("tag")), 400, "REPUTATION_VALIDATION");
        await Error(Post(path, Action("tag", until: T0)), 400, "REPUTATION_VALIDATION");
        await Error(Post(path, Action("tag", until: T0.AddDays(91))), 400, "REPUTATION_VALIDATION");
        await Error(Post(path, Action("untag", until: T0.AddDays(91))), 400, "REPUTATION_VALIDATION");
        await Error(Post(path, Action("restrict", until: T0.AddDays(366))), 400, "REPUTATION_VALIDATION");
        await Error(Post(path, Action("restrict", until: T0.AddSeconds(-1))), 400, "REPUTATION_VALIDATION");
        await Error(Post("/admin/users/buyer-1/reputation", Action("tag", until: T0.AddDays(1))), 400, "REPUTATION_VALIDATION");
        await Error(Post("/admin/users/ghost/reputation", Action("tag", until: T0.AddDays(1))), 404, "REPUTATION_NOT_FOUND");
        _repo.Users["trucker-1"].DeletionState = "in_progress";
        await Error(Post("/admin/users/trucker-1/reputation", Action("tag", until: T0.AddDays(1))), 404, "REPUTATION_NOT_FOUND");

        _repo.Committed.Should().BeEmpty();
        _auditRows.Should().BeEmpty();
        // The limits themselves are allowed.
        await Ok(Post(path, Action("tag", until: T0.AddDays(90))));
        _clock.Now = T0.AddMilliseconds(1);
        await Ok(Post(path, Action("restrict", until: T0.AddDays(365))));
    }

    [Fact]
    public async Task TwoAdmins_RestrictingAtOnce_OnlyOneRestrictionIsWritten()
    {
        _repo.BeforeCommit = async _ =>
        {
            var other = await Service().ApplyAdminActionAsync(
                "farmer-1", "restrict", "Other admin's reason.", T0.AddDays(7), "admin-2", new TestLambdaLogger());
            other.Outcome.Should().Be(ReputationAdminOutcome.Applied);
        };

        await Error(Post("/admin/users/farmer-1/reputation", Action("restrict", until: T0.AddDays(60))), 409, "REPUTATION_ALREADY_RESTRICTED");

        _repo.RowsOf("farmer-1").Where(r => r.Code == ReputationCodes.Restriction).Should().ContainSingle()
            .Which.By.Should().Be("admin-2");
    }

    [Fact]
    public async Task ACopyThatFails_DoesNotFailTheAction_AndTheHealMarkerStays()
    {
        _copies.RefreshOwnerRowsAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<OwnerReputationFields>())
            .Returns<Task<int>>(_ => throw new AmazonDynamoDBException("throttled"));

        await Ok(Post("/admin/users/farmer-1/reputation", Action("restrict", until: T0.AddDays(60))));

        _repo.RowsOf("farmer-1").Should().Contain(r => r.Code == ReputationCodes.Heal, "the daily job retries the copy");
        ((TestLambdaLogger)_ctx.Logger).Buffer.ToString().Should().Contain("REPUTATION_COPY_FAILED step=admin_restrict");
        _auditRows.Should().ContainSingle();
    }

    // ===== FUP-199: each change has exactly one audit row, written by a replay when the first write failed =====

    [Fact]
    public async Task ADecisionsAudit_IsKeyedAtTheDecision_AndAReplayAfterItWritesNoSecond()
    {
        await Penalty("farmer-1", "CANCEL#o1", T0.AddDays(-1));
        await Appeal("farmer-1", "CANCEL#o1");

        await Ok(Post(DecisionPath("farmer-1", "CANCEL#o1"),
            Decision("uphold", "The buyer confirmed the cancel.", seen: SeenText("farmer-1", "CANCEL#o1"))));
        _clock.Now = T0.AddMinutes(5);
        (await Ok(Post(DecisionPath("farmer-1", "CANCEL#o1"), Decision("uphold"))))
            .GetProperty("alreadyDecided").GetBoolean().Should().BeTrue();

        var audit = _auditRows.Should().ContainSingle().Subject;
        audit.ConditionExpression.Should().Be("attribute_not_exists(transactionId)");
        audit.Item["transactionId"].S.Should().Be("farmer-1");
        audit.Item["timestamp"].S.Should().Be(_repo.Row("farmer-1", "CANCEL#o1").DecidedAt).And.Be(ReputationPolicy.Iso(T0));
        audit.Item["action"].S.Should().Be("reputation_upheld");
        audit.Item["fromState"].S.Should().Be("tier=warning;points=3");
        audit.Item["metadata"].S.Should().Be("event=CANCEL#o1;note=The buyer confirmed the cancel.");
    }

    [Fact]
    public async Task ADecisionWhoseAuditWriteFailed_IsAuditedByTheReplay_Once()
    {
        await Penalty("farmer-1", "CANCEL#o1", T0.AddDays(-3), ReputationCodes.LateCancel);
        await Penalty("farmer-1", "CANCEL#o2", T0.AddDays(-2), ReputationCodes.LateCancel, "buyer-2");
        _failingAuditWrites = 1;

        var first = await Ok(Post(DecisionPath("farmer-1", "CANCEL#o1"), Decision("excuse")));

        first.GetProperty("alreadyDecided").GetBoolean().Should().BeFalse("the action stands without its audit row");
        _repo.Row("farmer-1", "CANCEL#o1").Status.Should().Be(ReputationStatuses.Excused);
        _auditRows.Should().BeEmpty();
        ((TestLambdaLogger)_ctx.Logger).Buffer.ToString().Should().Contain("transaction-audit write failed (non-fatal)");

        // Another admin sends the same decision later (a retry, a second tab), with another note.
        _clock.Now = T0.AddMinutes(5);
        for (var i = 0; i < 2; i++)
        {
            (await Ok(Request("POST", DecisionPath("farmer-1", "CANCEL#o1"), Decision("excuse", "Another note."), sub: "admin-2")))
                .GetProperty("alreadyDecided").GetBoolean().Should().BeTrue();
        }

        var audit = _auditRows.Should().ContainSingle("the replay wrote the missing row, the next replay found it").Subject;
        audit.Item["transactionId"].S.Should().Be("farmer-1");
        audit.Item["timestamp"].S.Should().Be(ReputationPolicy.Iso(T0), "the decision's own time, not the replay's");
        audit.Item["action"].S.Should().Be("reputation_excused");
        audit.Item["entityType"].S.Should().Be("user");
        audit.Item["entityId"].S.Should().Be("farmer-1");
        audit.Item["actor"].S.Should().Be("admin-1", "the admin who decided, not the one who replayed");
        audit.Item.Should().NotContainKey("fromState", "the replay does not know the state before the decision");
        audit.Item["toState"].S.Should().Be("tier=warning;points=4");
        audit.Item["metadata"].S.Should().Be("event=CANCEL#o1;note=Flood closed the road.;replayedBy=admin-2");
        audit.Item.Should().NotContainKey("ipAddress");
    }

    [Theory]
    [InlineData("tag", "reputation_tagged", "OVERRIDE#")]
    [InlineData("untag", "reputation_untagged", "OVERRIDE#")]
    [InlineData("restrict", "reputation_restricted", "RESTRICTION#")]
    public async Task AnActionWhoseAuditWriteFailed_IsAuditedByTheReplay_AtItsSystemRowsTime(string action, string audited, string slot)
    {
        _failingAuditWrites = 1;
        await Ok(Post("/admin/users/trucker-1/reputation", Action(action, until: T0.AddDays(30))));
        _auditRows.Should().BeEmpty();
        var systemRow = _repo.RowsOf("trucker-1").Single(r => r.EventId.StartsWith(slot, StringComparison.Ordinal));

        _clock.Now = T0.AddMinutes(5);
        for (var i = 0; i < 2; i++)
        {
            (await Ok(Request("POST", "/admin/users/trucker-1/reputation", Action(action, until: T0.AddDays(30)), sub: "admin-2")))
                .GetProperty("alreadyApplied").GetBoolean().Should().BeTrue();
        }

        var audit = _auditRows.Should().ContainSingle().Subject;
        audit.Item["action"].S.Should().Be(audited);
        audit.Item["timestamp"].S.Should().Be(ReputationPolicy.Iso(T0)).And.Be(systemRow.EventId[slot.Length..]);
        audit.Item["actor"].S.Should().Be("admin-1");
        audit.Item["metadata"].S.Should().Be(
            $"reason=Repeated complaints from three buyers.;until={ReputationPolicy.Iso(T0.AddDays(30))};replayedBy=admin-2");
    }

    // ===== FUP-591: a lift has no replay, so the next lift, refused, writes the row the lift's own write lost =====

    [Fact]
    public async Task ALiftWhoseAuditWriteFailed_IsAuditedByTheNextLift_Once_AndTheAnswerStays409()
    {
        await Ok(Post("/admin/users/trucker-1/reputation", Action("restrict", until: T0.AddDays(60))));
        _clock.Now = T0.AddHours(1);
        _failingAuditWrites = 1;

        (await Ok(Post("/admin/users/trucker-1/reputation", Action("lift", "The buyers withdrew their complaints."))))
            .GetProperty("reputation").GetProperty("tier").GetString().Should().Be("good", "the lift stands without its audit row");
        var lifted = _repo.RowsOf("trucker-1").Single(r => r.Code == ReputationCodes.Restriction);
        lifted.Status.Should().Be(ReputationStatuses.Lifted);
        lifted.LiftReason.Should().Be("The buyers withdrew their complaints.");
        _auditRows.Select(a => a.Item["action"].S).Should().Equal("reputation_restricted");

        // Another admin lifts again later (a retry, a second tab), with another reason: nothing to lift.
        _clock.Now = T0.AddHours(2);
        for (var i = 0; i < 2; i++)
        {
            var refused = await Function().FunctionHandler(
                Request("POST", "/admin/users/trucker-1/reputation", Action("lift", "Lifting it again."), sub: "admin-2"), _ctx);
            refused.StatusCode.Should().Be(409, refused.Body);
            refused.Body.Should().Contain(AdminFunction.ReputationNotRestrictedCode);
        }

        var audit = _auditRows.Where(a => a.Item["action"].S == "reputation_lifted").Should()
            .ContainSingle("the first refused lift wrote the missing row, the second found it").Subject;
        audit.ConditionExpression.Should().Be("attribute_not_exists(transactionId)");
        audit.Item["transactionId"].S.Should().Be("trucker-1");
        audit.Item["timestamp"].S.Should().Be(lifted.LiftedAt).And.Be(ReputationPolicy.Iso(T0.AddHours(1)), "the lift's own time");
        audit.Item["actor"].S.Should().Be("admin-1", "the admin who lifted, not the one who tried again");
        audit.Item.Should().NotContainKey("fromState", "the refused lift does not know the state before the lift");
        audit.Item["toState"].S.Should().Be("tier=good;points=0");
        audit.Item["metadata"].S.Should().Be(
            $"reason=The buyers withdrew their complaints.;lifted={lifted.EventId};cause=admin;was={ReputationPolicy.Iso(T0.AddDays(60))}"
            + ";replayedBy=admin-2");
        audit.Item.Should().NotContainKey("ipAddress");
        _repo.RowsOf("trucker-1").Single(r => r.Code == ReputationCodes.Restriction).Version.Should().Be(lifted.Version,
            "the refused lift writes no reputation row");
    }

    [Fact]
    public async Task ALiftThatWasAudited_IsNotAuditedAgain_ByTheNextLift()
    {
        await Ok(Post("/admin/users/trucker-1/reputation", Action("restrict", until: T0.AddDays(60))));
        _clock.Now = T0.AddHours(1);
        await Ok(Post("/admin/users/trucker-1/reputation", Action("lift", "The buyers withdrew their complaints.")));

        _clock.Now = T0.AddHours(2);
        await Error(Post("/admin/users/trucker-1/reputation", Action("lift")), 409, "REPUTATION_NOT_RESTRICTED");

        _auditRows.Select(a => a.Item["action"].S).Should().Equal("reputation_restricted", "reputation_lifted");
        _auditRows[1].Item.Should().ContainKey("fromState", "the lift's own row stays as it wrote it");
    }

    [Fact]
    public async Task AnExcusesLift_IsNotTakenForAnAdminLift_SoTheDecisionKeepsItsOwnRow()
    {
        await Penalty("farmer-1", "CANCEL#o1", T0.AddDays(-3), ReputationCodes.LateCancel);
        await Penalty("farmer-1", "CANCEL#o2", T0.AddDays(-2), ReputationCodes.LateCancel, "buyer-2");
        await Penalty("farmer-1", "CANCEL#o3", T0.AddDays(-1), ReputationCodes.LateCancel, "buyer-3");
        _failingAuditWrites = 1;

        await Ok(Post(DecisionPath("farmer-1", "CANCEL#o1"), Decision("excuse")));
        var lifted = _repo.RowsOf("farmer-1").Single(r => r.Code == ReputationCodes.Restriction);
        lifted.Status.Should().Be(ReputationStatuses.Lifted, "the excuse brought the points under the restriction");
        lifted.LiftReason.Should().BeNull();
        _auditRows.Should().BeEmpty();

        // A lift finds nothing in force, and the excuse's lift (at the decision's key) is not a lift to audit.
        _clock.Now = T0.AddMinutes(5);
        await Error(Post("/admin/users/farmer-1/reputation", Action("lift")), 409, "REPUTATION_NOT_RESTRICTED");
        _auditRows.Should().BeEmpty();

        // The decision's own replay still writes the decision's row there.
        (await Ok(Post(DecisionPath("farmer-1", "CANCEL#o1"), Decision("excuse"))))
            .GetProperty("alreadyDecided").GetBoolean().Should().BeTrue();
        var audit = _auditRows.Should().ContainSingle().Subject;
        audit.Item["action"].S.Should().Be("reputation_excused");
        audit.Item["timestamp"].S.Should().Be(lifted.LiftedAt);
    }

    // ===== privacy: nothing admin-only reaches the party's own view =====

    [Fact]
    public async Task ThePartysOwnView_ShowsTheDecisionNote_ButNeverTheAdminsIdTheBuyerOrBasePoints()
    {
        await Penalty("farmer-1", "CANCEL#o1", T0.AddDays(-2), ReputationCodes.LateCancel, "buyer-secret");
        await Penalty("farmer-1", "CANCEL#o2", T0.AddDays(-1), ReputationCodes.LateCancel, "buyer-secret-2");
        await Appeal("farmer-1", "CANCEL#o1");
        await Ok(Post(DecisionPath("farmer-1", "CANCEL#o1"),
            Decision("uphold", "The buyer confirmed the cancel.", seen: SeenText("farmer-1", "CANCEL#o1"))));
        _clock.Now = T0.AddMinutes(1);
        await Ok(Post("/admin/users/farmer-1/reputation", Action("tag", until: T0.AddDays(30))));

        var party = new ReputationFunction(_repo, Service()) { PenaltiesEnabled = true, Clock = () => _clock.Now };
        APIGatewayProxyRequest Own(string path) => new()
        {
            HttpMethod = "GET",
            Path = path,
            RequestContext = new APIGatewayProxyRequest.ProxyRequestContext
            {
                Authorizer = new APIGatewayCustomAuthorizerContext { { "sub", "farmer-1" }, { "custom:role", "farmer" } }
            }
        };

        var me = await party.FunctionHandler(Own("/reputation/me"), _ctx);
        var events = await party.FunctionHandler(Own("/reputation/me/events"), _ctx);

        me.StatusCode.Should().Be(200, me.Body);
        events.StatusCode.Should().Be(200, events.Body);
        me.Body.Should().Contain("\"tag\":\"low\"").And.Contain("Repeated complaints from three buyers.");
        events.Body.Should().Contain("The buyer confirmed the cancel.", "the party reads the admin's note");
        foreach (var body in new[] { me.Body, events.Body })
        {
            body.Should().NotContain("admin-1").And.NotContain("decidedBy").And.NotContain("\"by\"")
                .And.NotContain("buyer-secret").And.NotContain("basePoints").And.NotContain("OVERRIDE#");
        }

        // And the admin routes are not reachable with an app user's claims.
        await Error(Request("GET", "/admin/users/farmer-1/reputation", null, groups: null, role: "farmer"), 403, "ADMIN_001");
    }

    // ===== FUP-163: a suspend reaches the listings in the same request =====

    [Theory]
    [InlineData("suspend", true, "restricted")]
    [InlineData("unsuspend", false, "good")]
    public async Task SuspendAndUnsuspend_RefreshTheCopiesAtOnce(string action, bool suspended, string tier)
    {
        _repo.Users["farmer-1"].Suspended = suspended;
        if (!suspended)
        {
            // The stored state of a suspended account, before the unsuspend.
            _repo.Users["farmer-1"].Map = new ReputationMapWrite
            {
                Aggregate = new ReputationAggregate { Tier = "restricted" },
                Version = 1,
                UpdatedAt = T0.AddDays(-1)
            };
        }

        var fn = new AdminFunction(_dynamoDb, UsersTable)
        {
            ReputationPenaltiesEnabled = true,
            ReputationEventsTable = "reputation-events",
            ReputationRepo = _repo,
            ReputationSvc = Service()
        };

        var response = await fn.FunctionHandler(
            Post("/admin/users/farmer-1/action", JsonSerializer.Serialize(new Dictionary<string, string> { ["action"] = action, ["reason"] = "fraud" })),
            _ctx);

        response.StatusCode.Should().Be(200, response.Body);
        _copied.Should().ContainSingle().Which.Should().Match<(string User, OwnerReputationFields Fields)>(c =>
            c.User == "farmer-1" && c.Fields.Tier == tier);
        _repo.Users["farmer-1"].Map!.Aggregate.Tier.Should().Be(tier);
        _repo.RowsOf("farmer-1").Should().ContainSingle(r => r.Code == ReputationCodes.TierChanged && r.ToTier == tier);
    }

    [Fact]
    public async Task Suspend_EndsTheSessionsFirst_ThenRefreshesTheCopies()
    {
        _repo.Users["farmer-1"].Suspended = true;
        var order = new List<string>();
        var cognito = Substitute.For<ICognitoAuthService>();
        cognito.AdminDisableUserAsync(Arg.Any<string>()).Returns(_ =>
        {
            order.Add("disable");
            return AuthResult<bool>.Success(true);
        });
        cognito.AdminGlobalSignOutAsync(Arg.Any<string>()).Returns(_ =>
        {
            order.Add("sign-out");
            return AuthResult<bool>.Success(true);
        });
        _dynamoDb.GetItemAsync(Arg.Any<GetItemRequest>(), Arg.Any<CancellationToken>())
            .Returns(new GetItemResponse
            {
                Item = new Dictionary<string, AttributeValue> { ["phoneNumber"] = new() { S = "+251911000001" } }
            });
        _dynamoDb.UpdateItemAsync(Arg.Any<UpdateItemRequest>(), Arg.Any<CancellationToken>()).Returns(call =>
        {
            if (call.Arg<UpdateItemRequest>().TableName == "reputation-events")
            {
                order.Add("marker");
            }

            return new UpdateItemResponse();
        });
        _copies.RefreshOwnerRowsAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<OwnerReputationFields>()).Returns(_ =>
        {
            order.Add("copies");
            return 1;
        });
        var fn = new AdminFunction(_dynamoDb, UsersTable, cognitoAuth: cognito)
        {
            ReputationPenaltiesEnabled = true,
            ReputationEventsTable = "reputation-events",
            ReputationRepo = _repo,
            ReputationSvc = Service()
        };

        var response = await fn.FunctionHandler(
            Post("/admin/users/farmer-1/action", JsonSerializer.Serialize(new Dictionary<string, string> { ["action"] = "suspend", ["reason"] = "fraud" })),
            _ctx);

        response.StatusCode.Should().Be(200, response.Body);
        // The marker is left at once (the fallback); the refresh waits until the sessions are ended.
        order.Should().Equal("marker", "disable", "sign-out", "copies");
    }

    [Fact]
    public async Task Suspend_WithTheFlagOff_TouchesNoReputation()
    {
        _repo.Users["farmer-1"].Suspended = true;
        var fn = new AdminFunction(_dynamoDb, UsersTable)
        {
            ReputationPenaltiesEnabled = false,
            ReputationEventsTable = "reputation-events",
            ReputationRepo = _repo,
            ReputationSvc = Service()
        };

        var response = await fn.FunctionHandler(
            Post("/admin/users/farmer-1/action", JsonSerializer.Serialize(new Dictionary<string, string> { ["action"] = "suspend", ["reason"] = "fraud" })),
            _ctx);

        response.StatusCode.Should().Be(200, response.Body);
        _copied.Should().BeEmpty();
        _repo.Committed.Should().BeEmpty();
    }

    // ===== helpers =====

    private static APIGatewayProxyRequest Get(string path, Dictionary<string, string>? query = null)
        => Request("GET", path, null, query: query);

    private static APIGatewayProxyRequest Post(string path, string body) => Request("POST", path, body);

    private static APIGatewayProxyRequest Request(
        string method, string path, string? body, string? groups = "admin", string? role = null, Dictionary<string, string>? query = null,
        string sub = "admin-1")
    {
        var authorizer = new APIGatewayCustomAuthorizerContext { { "sub", sub } };
        if (groups != null)
        {
            authorizer["cognito:groups"] = groups;
        }

        if (role != null)
        {
            authorizer["custom:role"] = role;
        }

        return new APIGatewayProxyRequest
        {
            HttpMethod = method,
            Path = path,
            Body = body,
            QueryStringParameters = query,
            RequestContext = new APIGatewayProxyRequest.ProxyRequestContext { Authorizer = authorizer }
        };
    }

    private async Task<JsonElement> Ok(APIGatewayProxyRequest request, bool penalties = true)
    {
        var response = await Function(penalties).FunctionHandler(request, _ctx);
        response.StatusCode.Should().Be(200, response.Body);
        return JsonDocument.Parse(response.Body).RootElement.Clone();
    }

    private async Task Error(APIGatewayProxyRequest request, int status, string code, bool penalties = true)
    {
        var response = await Function(penalties).FunctionHandler(request, _ctx);
        response.StatusCode.Should().Be(status, response.Body);
        JsonDocument.Parse(response.Body).RootElement.GetProperty("error").GetProperty("code").GetString().Should().Be(code);
    }
}
