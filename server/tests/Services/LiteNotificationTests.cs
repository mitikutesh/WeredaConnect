using System.Text;
using System.Text.Json;
using Amazon.Lambda.TestUtilities;
using Amazon.SimpleNotificationService;
using Amazon.SimpleNotificationService.Model;
using FluentAssertions;
using NSubstitute;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Functions;
using WeredaConnect.Server.Helpers;
using WeredaConnect.Server.Services;
using Xunit;

namespace WeredaConnect.Server.Tests.Services;

/// <summary>
/// WC-281 (specs/contracts/lite-mode.md section 6): who is told what about a request. The farmer
/// when it arrives (the row's INSERT) and when a pending one is cancelled or expires; the buyer when
/// it is accepted, rejected, completed, cancelled or expires. The words speak of a request and never
/// of money, and no payment, payout, refund or dispute type is written.
/// </summary>
public class LiteNotificationTests
{
    private const string Buyer = "buyer-1";
    private const string Farmer = "farmer-1";
    private static readonly DateTime RecordTime = new(2026, 12, 20, 8, 15, 0, DateTimeKind.Utc);

    private static readonly string[] MoneyTypes =
    {
        NotificationTypes.PaymentConfirmed, NotificationTypes.PaymentFailed, NotificationTypes.OrderExpiredUnpaid,
        NotificationTypes.RefundSent, NotificationTypes.PayoutSent, NotificationTypes.PayoutBlocked,
        NotificationTypes.PayoutProcessing, NotificationTypes.DeliveredPayoutPending, NotificationTypes.DisputeOpened,
        NotificationTypes.DisputeReceived, NotificationTypes.DisputeResolved, NotificationTypes.OrderCommissionChanged
    };

    private static StreamImage Row(string status, params (string Key, object? Value)[] extra)
    {
        var attributes = new Dictionary<string, object?>
        {
            ["orderId"] = "order-1",
            ["buyerId"] = Buyer,
            ["farmerId"] = Farmer,
            ["buyerName"] = "Meron Alemu",
            ["farmerName"] = "Abebe Kebede",
            ["cropType"] = "teff",
            ["quantity"] = 500,
            ["orderTotal"] = 22750,
            ["cropCost"] = 22750,
            ["status"] = status
        };
        foreach (var (key, value) in extra)
        {
            attributes[key] = value;
        }

        return NotificationRulesTests.Image(attributes);
    }

    private static readonly StreamImage None = new(null);

    private static IReadOnlyList<NotificationEvent> Modify(StreamImage old, StreamImage row)
        => NotificationRules.DeriveLite(NotificationRules.OrdersTable, NotificationRules.ModifyEvent, old, row, RecordTime);

    // ===== the rules =====

    [Fact]
    public void ANewRequest_TellsTheFarmer_OnTheInsert()
    {
        var events = NotificationRules.DeriveLite(
            NotificationRules.OrdersTable, NotificationRules.InsertEvent, None, Row("created"), RecordTime);

        var request = events.Should().ContainSingle().Subject;
        request.RecipientUserId.Should().Be(Farmer);
        request.Type.Should().Be(NotificationTypes.OrderRequest);
        request.Push.Should().BeTrue();
        request.Params[NotificationParams.BuyerName].Should().Be("Meron Alemu");
        request.Params.Should().NotContainKey(NotificationParams.AmountEtb);
    }

    [Fact]
    public void InTheFullApp_AnInsertTellsNobody()
    {
        NotificationRules.Derive(
            NotificationRules.OrdersTable, NotificationRules.InsertEvent, None, Row("created"), RecordTime)
            .Should().BeEmpty();
    }

    [Fact]
    public void AnAccept_TellsTheBuyer_NotTheFarmerWhoAccepted()
    {
        var events = Modify(Row("created"), Row("accepted"));

        events.Should().ContainSingle();
        events[0].RecipientUserId.Should().Be(Buyer);
        events[0].Type.Should().Be(NotificationTypes.OrderConfirmed);
    }

    [Fact]
    public void ARejection_TellsTheBuyer()
    {
        var events = Modify(Row("created"), Row("rejected"));

        events.Should().ContainSingle();
        events[0].RecipientUserId.Should().Be(Buyer);
        events[0].Type.Should().Be(NotificationTypes.OrderRejected);
    }

    [Theory]
    [InlineData("farmer", Buyer)]
    [InlineData("buyer", Farmer)]
    [InlineData(null, Buyer)]
    public void ACompletion_TellsTheOneWhoDidNotMarkIt(string? settledBy, string told)
    {
        var events = Modify(Row("accepted"), Row("settled", ("settledBy", settledBy)));

        events.Should().ContainSingle();
        events[0].RecipientUserId.Should().Be(told);
        events[0].Type.Should().Be(NotificationTypes.OrderSettled);
    }

    [Fact]
    public void TheBuyersWithdrawalOfAPendingRequest_TellsTheFarmer()
    {
        var events = Modify(Row("created"), Row("cancelled", ("cancelReason", "buyer_withdrew"), ("cancelledBy", "buyer")));

        events.Should().ContainSingle();
        events[0].RecipientUserId.Should().Be(Farmer);
        events[0].Type.Should().Be(NotificationTypes.OrderCancelled);
        events[0].Params[NotificationParams.CancelledBy].Should().Be("buyer");
    }

    [Fact]
    public void AnExpiredPendingRequest_TellsBoth()
    {
        var events = Modify(Row("created"), Row("cancelled", ("cancelReason", "request_expired"), ("cancelledBy", "system")));

        events.Select(e => e.RecipientUserId).Should().BeEquivalentTo(Buyer, Farmer);
        events.Should().OnlyContain(e => e.Type == NotificationTypes.RequestExpired);
        events.Should().OnlyContain(e => e.Params[NotificationParams.Reason] == "request_expired");
    }

    [Fact]
    public void AnAcceptedRequestTheCronClosed_TellsBoth()
    {
        var events = Modify(Row("accepted"),
            Row("cancelled", ("cancelReason", "request_closed_unconfirmed"), ("cancelledBy", "system")));

        events.Select(e => e.RecipientUserId).Should().BeEquivalentTo(Buyer, Farmer);
        events.Should().OnlyContain(e => e.Type == NotificationTypes.OrderCancelled);
        events.Should().OnlyContain(e => e.Params[NotificationParams.Reason] == "request_closed_unconfirmed");
    }

    [Theory]
    [InlineData("farmer", Buyer)]
    [InlineData("buyer", Farmer)]
    public void CancellingAnAcceptedRequest_TellsTheOtherParty(string cancelledBy, string told)
    {
        var events = Modify(Row("accepted"), Row("cancelled", ("cancelledBy", cancelledBy), ("faultParty", "none")));

        events.Should().ContainSingle();
        events[0].RecipientUserId.Should().Be(told);
        events[0].Type.Should().Be(NotificationTypes.OrderCancelled);
    }

    [Fact]
    public void ABuyersOwnCancelText_NeverBecomesAReason()
    {
        var events = Modify(Row("created"), Row("cancelled", ("cancelReason", "call me 0911223344"), ("cancelledBy", "buyer")));

        events.Should().ContainSingle();
        events[0].Params.Should().NotContainKey(NotificationParams.Reason);
    }

    [Fact]
    public void AWriteThatDoesNotMoveTheStatus_TellsNobody()
    {
        Modify(Row("accepted"), Row("accepted", ("dropoffNote", "By the mill"))).Should().BeEmpty();
    }

    [Theory]
    [InlineData(NotificationRules.DeliveriesTable, NotificationRules.InsertEvent)]
    [InlineData(NotificationRules.DeliveriesTable, NotificationRules.ModifyEvent)]
    [InlineData(NotificationRules.EscrowsTable, NotificationRules.ModifyEvent)]
    public void DeliveriesAndEscrows_NeverSpeak(string table, string eventName)
    {
        NotificationRules.DeriveLite(table, eventName, Row("created"), Row("accepted"), RecordTime).Should().BeEmpty();
    }

    [Fact]
    public void NoRequestEvent_IsAPaymentPayoutRefundOrDisputeType()
    {
        var statuses = new[] { "created", "accepted", "rejected", "cancelled", "settled" };
        var all = statuses.SelectMany(from => statuses.Select(to => Modify(Row(from), Row(to))))
            .SelectMany(e => e)
            .Concat(NotificationRules.DeriveLite(
                NotificationRules.OrdersTable, NotificationRules.InsertEvent, None, Row("created"), RecordTime))
            .ToList();

        all.Should().NotBeEmpty();
        all.Select(e => e.Type).Should().NotIntersectWith(MoneyTypes);
        all.Should().OnlyContain(e => !e.Params.ContainsKey(NotificationParams.AmountEtb));
    }

    // ===== the words =====

    private static readonly Dictionary<string, string> Full = new()
    {
        [NotificationParams.BuyerName] = "Meron Alemu",
        [NotificationParams.FarmerName] = "Abebe Kebede",
        [NotificationParams.CropType] = "teff",
        [NotificationParams.QuantityKg] = "500"
    };

    public static IEnumerable<object[]> LiteKeysAndLanguages()
        => PushText.LiteKeys.SelectMany(key => PushText.Languages.Select(language => new object[] { key, language }));

    [Theory]
    [MemberData(nameof(LiteKeysAndLanguages))]
    public void EveryRequestText_ExistsInEveryLanguage_AndSaysNothingOfMoney(string key, string language)
    {
        var cut = key.IndexOf('#');
        var type = cut < 0 ? key : key[..cut];
        var p = new Dictionary<string, string>(Full);
        if (cut >= 0)
        {
            p[NotificationParams.Reason] = key[(cut + 1)..];
        }

        var (title, body) = PushText.RenderLite(type, language, p);

        title.Should().NotBeNullOrWhiteSpace();
        body.Should().NotBeNullOrWhiteSpace();
        (title + body).Should().NotContain("{").And.NotContain("[");
        var text = (title + " " + body).ToLowerInvariant();
        foreach (var word in new[]
                 {
                     "pay", "paid", "money", "refund", "escrow", "payout", "dispute", "held", "etb", "birr",
                     "ገንዘብ", "ክፍያ", "ብር", "ተመላሽ", "maallaq", "kaffal", "birrii"
                 })
        {
            text.Should().NotContain(word);
        }
    }

    [Fact]
    public void TheRequestTexts_CoverEveryTypeTheRulesWrite()
    {
        PushText.LiteKeys.Should().BeEquivalentTo(
            NotificationTypes.OrderRequest, NotificationTypes.OrderConfirmed, NotificationTypes.OrderRejected,
            NotificationTypes.OrderSettled, NotificationTypes.OrderCancelled, NotificationTypes.RequestExpired,
            "order_cancelled#request_closed_unconfirmed");
    }

    [Fact]
    public void TheEnglishWords_SpeakOfARequest()
    {
        PushText.RenderLite(NotificationTypes.OrderRequest, "en", Full).Should().Be((
            "New request: 500 kg teff",
            "Buyer Meron Alemu sent you a request. Please accept or decline it."));
        PushText.RenderLite(NotificationTypes.OrderRejected, "en", Full).Body
            .Should().Be("Farmer Abebe Kebede declined your request for 500 kg teff.");
        PushText.RenderLite(NotificationTypes.OrderCancelled, "en",
                new Dictionary<string, string>(Full) { [NotificationParams.Reason] = "request_closed_unconfirmed" }).Body
            .Should().Be("The request for 500 kg teff closed because it was not marked complete in time.");
    }

    [Fact]
    public void InTheFullApp_TheWordsAreUnchanged()
    {
        PushText.Render(NotificationTypes.OrderRejected, "en", Full).Body.Should().Contain("Your money will be returned");
    }

    [Fact]
    public void ATypeWithoutRequestWords_KeepsTheFullAppsWords()
    {
        PushText.RenderLite(NotificationTypes.TierChanged, "en", Full)
            .Should().Be(PushText.Render(NotificationTypes.TierChanged, "en", Full));
    }

    // ===== through the stream function =====

    private const string OrdersArn = "arn:aws:dynamodb:eu-north-1:123:table/wereda-connect-dev-orders/stream/2026-10-26T00:00:00.000";
    private const long RecordEpochSeconds = 1797754500;

    private readonly IDeviceTokenRepository _devices = Substitute.For<IDeviceTokenRepository>();
    private readonly IUserRepository _users = Substitute.For<IUserRepository>();
    private readonly INotificationRepository _inbox = Substitute.For<INotificationRepository>();
    private readonly IAmazonSimpleNotificationService _sns = Substitute.For<IAmazonSimpleNotificationService>();
    private readonly List<NotificationRow> _rows = new();
    private readonly List<PublishRequest> _published = new();

    private OrderNotifyStreamFunction Stream(bool paymentsEnabled)
    {
        _inbox.TryPutAsync(Arg.Do<NotificationRow>(r => _rows.Add(r))).Returns(true);
        _sns.PublishAsync(Arg.Do<PublishRequest>(r => _published.Add(r)), Arg.Any<CancellationToken>())
            .Returns(new PublishResponse());
        _devices.GetEndpointArnsByUserAsync(Arg.Any<string>()).Returns(call => new List<string> { "arn:endpoint/" + call.Arg<string>() });
        _users.GetPreferredLanguagesAsync(Arg.Any<IReadOnlyCollection<string>>())
            .Returns(new Dictionary<string, string> { [Buyer] = "en", [Farmer] = "en" });
        return new OrderNotifyStreamFunction(_devices, _users, _inbox, _sns) { PaymentsEnabled = paymentsEnabled };
    }

    private const string Common = """
        "orderId": { "S": "order-1" }, "buyerId": { "S": "buyer-1" }, "farmerId": { "S": "farmer-1" },
        "buyerName": { "S": "Meron Alemu" }, "farmerName": { "S": "Abebe Kebede" },
        "cropType": { "S": "teff" }, "quantity": { "N": "500" }, "orderTotal": { "N": "22750" }
        """;

    private static string Record(string eventName, string? oldStatus, string newStatus, string extra = "")
    {
        var old = oldStatus == null ? "" : $$"""
            "OldImage": { {{Common}}, "status": { "S": "{{oldStatus}}" } },
            """;
        return $$"""
            {
              "eventName": "{{eventName}}",
              "eventSourceARN": "{{OrdersArn}}",
              "dynamodb": {
                "ApproximateCreationDateTime": {{RecordEpochSeconds}},
                "SequenceNumber": "seq-1",
                {{old}}
                "NewImage": { {{Common}}, "status": { "S": "{{newStatus}}" }{{extra}} }
              }
            }
            """;
    }

    private static Task<WeredaConnect.Server.Models.StreamBatchResponse> RunAsync(OrderNotifyStreamFunction function, string record)
        => function.ProcessBatchAsync(
            new MemoryStream(Encoding.UTF8.GetBytes($"{{\"Records\":[{record}]}}")), new TestLambdaContext());

    private static string TitleOf(PublishRequest push)
        => JsonDocument.Parse(JsonDocument.Parse(push.Message).RootElement.GetProperty("GCM").GetString()!)
            .RootElement.GetProperty("notification").GetProperty("title").GetString()!;

    [Fact]
    public async Task TheInsertOfARequest_WritesTheFarmersInboxRow_AndPushesRequestWords()
    {
        var response = await RunAsync(Stream(paymentsEnabled: false), Record("INSERT", null, "created"));

        response.BatchItemFailures.Should().BeEmpty();
        var row = _rows.Should().ContainSingle().Subject;
        row.UserId.Should().Be(Farmer);
        row.Type.Should().Be(NotificationTypes.OrderRequest);
        row.OrderId.Should().Be("order-1");
        var push = _published.Should().ContainSingle().Subject;
        push.TargetArn.Should().Be("arn:endpoint/" + Farmer);
        TitleOf(push).Should().Be("New request: 500 kg teff");
        push.Message.Should().NotContain("paid").And.NotContain("held safely");
    }

    [Fact]
    public async Task TheCancelOfAPendingRequest_ReachesTheFarmer()
    {
        var response = await RunAsync(Stream(paymentsEnabled: false), Record("MODIFY", "created", "cancelled",
            ", \"cancelReason\": { \"S\": \"buyer_withdrew\" }, \"cancelledBy\": { \"S\": \"buyer\" }"));

        response.BatchItemFailures.Should().BeEmpty();
        var row = _rows.Should().ContainSingle().Subject;
        row.UserId.Should().Be(Farmer);
        row.Type.Should().Be(NotificationTypes.OrderCancelled);
        TitleOf(_published.Should().ContainSingle().Subject).Should().Be("Request cancelled");
        _published[0].Message.Should().NotContain("money");
    }

    [Fact]
    public async Task InTheFullApp_TheInsertOfAnOrderWritesNothing()
    {
        var response = await RunAsync(Stream(paymentsEnabled: true), Record("INSERT", null, "created"));

        response.BatchItemFailures.Should().BeEmpty();
        _rows.Should().BeEmpty();
        _published.Should().BeEmpty();
    }
}
