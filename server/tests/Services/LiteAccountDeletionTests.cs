using Amazon.Lambda.TestUtilities;
using Amazon.SimpleNotificationService;
using Amazon.SimpleNotificationService.Model;
using FluentAssertions;
using NSubstitute;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Helpers;
using WeredaConnect.Server.Models;
using WeredaConnect.Server.Services;
using Xunit;

namespace WeredaConnect.Server.Tests.Services;

/// <summary>
/// WC-281 (specs/contracts/lite-mode.md section 2): in Lite no request blocks an account deletion,
/// and the open ones (<c>created</c>, <c>accepted</c>) are cancelled as the system with
/// <c>account_deleted</c>.
/// </summary>
public class LiteAccountDeletionTests
{
    private const string FarmerId = "farmer-1";
    private const string BuyerId = "buyer-1";

    private readonly FakeAccountDeletionRepository _repo = new();
    private readonly FakeTransactionAuditRepository _audit = new();
    private readonly ICognitoAuthService _cognito = Substitute.For<ICognitoAuthService>();
    private readonly IAmazonSimpleNotificationService _sns = Substitute.For<IAmazonSimpleNotificationService>();
    private readonly TestLambdaContext _context = new();
    private DateTime _now = new(2026, 12, 20, 10, 0, 0, DateTimeKind.Utc);

    public LiteAccountDeletionTests()
    {
        _cognito.AdminGlobalSignOutAsync(Arg.Any<string>()).Returns(AuthResult<bool>.Success(true));
        _cognito.AdminDeleteUserAsync(Arg.Any<string>()).Returns(AuthResult<bool>.Success(true));
        _sns.DeleteEndpointAsync(Arg.Any<DeleteEndpointRequest>(), Arg.Any<CancellationToken>())
            .Returns(new DeleteEndpointResponse());
    }

    private AccountDeletionService Service(bool paymentsEnabled) =>
        new(_repo, _cognito, _sns, _audit, () => _now = _now.AddMilliseconds(1)) { PaymentsEnabled = paymentsEnabled };

    private void AddUser(string userId, string role) => _repo.AddUser(new UserDto
    {
        UserId = userId,
        PhoneNumber = "+251911000001",
        DisplayName = "Abebe",
        Role = role,
        Woreda = "Adama",
        IsPhoneVerified = true,
        CreatedAt = "2026-01-01T00:00:00Z",
        UpdatedAt = "2026-01-01T00:00:00Z",
        Version = 3
    });

    private Dictionary<string, object> AddRequest(string orderId, string status)
    {
        var order = new Dictionary<string, object>
        {
            ["orderId"] = orderId,
            ["createdAt"] = "2026-12-01T00:00:00Z",
            ["status"] = status,
            ["buyerId"] = BuyerId,
            ["buyerName"] = "Buyer B",
            ["farmerId"] = FarmerId,
            ["farmerName"] = "Farmer F",
            ["listingId"] = "crop-1",
            ["version"] = "2"
        };
        _repo.Orders.Add(order);
        return order;
    }

    private Task<AccountDeletionOutcome> Delete(string userId, bool paymentsEnabled = false)
        => Service(paymentsEnabled).RequestAsync(userId, true, true,
            new AuditContext { Actor = userId, IpAddress = "203.0.113.7", CorrelationId = "corr-1" },
            DeletionBudget.Unlimited, _context);

    [Theory]
    [InlineData(FarmerId, "farmer")]
    [InlineData(BuyerId, "buyer")]
    public async Task OpenRequests_DoNotBlock_AndAreCancelledAsTheSystem(string userId, string role)
    {
        AddUser(userId, role);
        var pending = AddRequest("order-created", "created");
        var accepted = AddRequest("order-accepted", "accepted");

        var outcome = await Delete(userId);

        outcome.Result.Should().Be(AccountDeletionResult.Completed);
        outcome.Blockers.Should().BeEmpty();
        foreach (var order in new[] { pending, accepted })
        {
            order["status"].Should().Be("cancelled");
            order["cancelReason"].Should().Be("account_deleted");
            order["cancelledBy"].Should().Be("system");
        }

        _repo.Count(nameof(IAccountDeletionRepository.TryCancelRequestAsync)).Should().Be(2);
        _repo.Count(nameof(IAccountDeletionRepository.TryCancelUnpaidOrderAsync)).Should().Be(0);
    }

    [Theory]
    [InlineData("settled")]
    [InlineData("rejected")]
    [InlineData("cancelled")]
    public async Task AClosedRequest_IsLeftAsItIs(string status)
    {
        AddUser(FarmerId, "farmer");
        var order = AddRequest("order-1", status);

        var outcome = await Delete(FarmerId);

        outcome.Result.Should().Be(AccountDeletionResult.Completed);
        order["status"].Should().Be(status);
        _repo.Count(nameof(IAccountDeletionRepository.TryCancelRequestAsync)).Should().Be(0);
    }

    [Fact]
    public async Task InTheFullApp_AnAcceptedOrderStillBlocks()
    {
        AddUser(FarmerId, "farmer");
        var order = AddRequest("order-accepted", "accepted");

        var outcome = await Delete(FarmerId, paymentsEnabled: true);

        outcome.Result.Should().Be(AccountDeletionResult.Blocked);
        order["status"].Should().Be("accepted");
    }

    [Theory]
    [InlineData("paymentVerifiedAt", "2026-11-01T08:00:00Z")]
    [InlineData("telebirrTransId", "TX123")]
    public async Task AnAcceptedOrderOfTheFullAppThatHoldsMoney_StillBlocksInLite_AndIsNotCancelled(string mark, string value)
    {
        AddUser(FarmerId, "farmer");
        var order = AddRequest("order-paid", "accepted");
        order[mark] = value;

        var outcome = await Delete(FarmerId);

        outcome.Result.Should().Be(AccountDeletionResult.Blocked);
        order["status"].Should().Be("accepted");
        _repo.Count(nameof(IAccountDeletionRepository.TryCancelRequestAsync)).Should().Be(0);
    }

    [Theory]
    [InlineData("accepted")]
    [InlineData("settled")]
    public void ALegacyMoneyRow_KeepsTheFullRule_WhateverItsStatus(string status)
    {
        AccountDeletionPolicy.LiteOrderBlockerType(status, "farmer", buyerPaymentEvidence: false, legacyMoney: true)
            .Should().Be(AccountDeletionPolicy.OrderBlockerType(status, "farmer", buyerPaymentEvidence: false));
    }

    [Theory]
    [InlineData("accepted", null, null, false)]
    [InlineData("created", null, null, false)]
    [InlineData("settled", null, null, false)]
    [InlineData("funded", null, null, true)]
    [InlineData("in_transit", null, null, true)]
    [InlineData("accepted", "paymentVerifiedAt", "2026-11-01T08:00:00Z", true)]
    [InlineData("accepted", "paymentSubmittedAt", "2026-11-01T08:00:00Z", true)]
    [InlineData("created", "cbeTransactionId", "FT1", true)]
    [InlineData("cancelled", "telebirrMerchOrderId", "M1", true)]
    [InlineData("accepted", "paymentVerifiedAt", "", false)]
    public void ARowIsLegacyMoney_ByItsStatusOrAPaymentMark(string status, string? mark, string? value, bool legacy)
    {
        var order = new Dictionary<string, object> { ["orderId"] = "o", ["status"] = status };
        if (mark != null)
        {
            order[mark] = value!;
        }

        WeredaConnect.Server.Helpers.LiteRequests.IsLegacyMoneyOrder(order).Should().Be(legacy);
    }

    [Fact]
    public async Task ARowWithMoneyFromTheFullApp_StillBlocksInLite()
    {
        // Lite never writes this status; a row that has it holds money and is never orphaned.
        AddUser(FarmerId, "farmer");
        AddRequest("order-funded", "funded");

        var outcome = await Delete(FarmerId);

        outcome.Result.Should().Be(AccountDeletionResult.Blocked);
    }

    [Theory]
    [InlineData("created", true)]
    [InlineData("accepted", true)]
    [InlineData("settled", false)]
    [InlineData("rejected", false)]
    [InlineData("cancelled", false)]
    [InlineData("pending_payment", false)]
    public void OnlyCreatedAndAccepted_AreOpenRequests(string status, bool open)
    {
        AccountDeletionPolicy.IsOpenRequestStatus(status).Should().Be(open);
    }

    [Theory]
    [InlineData("created")]
    [InlineData("accepted")]
    [InlineData("rejected")]
    [InlineData("cancelled")]
    [InlineData("settled")]
    public void NoRequestStatus_Blocks(string status)
    {
        foreach (var role in new[] { "buyer", "farmer" })
        {
            AccountDeletionPolicy.LiteOrderBlockerType(status, role, buyerPaymentEvidence: false, legacyMoney: false).Should().BeNull();
        }
    }

    // ===== 1.1.2: an order of the full app that never took money is cancelled, not left open =====

    [Theory]
    [InlineData(BuyerId, "buyer", "pending_payment")]
    [InlineData(FarmerId, "farmer", "pending_payment")]
    [InlineData(BuyerId, "buyer", "payment_failed")]
    [InlineData(FarmerId, "farmer", "payment_failed")]
    public async Task AnUnpaidOrderOfTheFullApp_IsCancelledByTheDeletion(string userId, string role, string status)
    {
        AddUser(userId, role);
        var order = AddRequest("order-unpaid", status);

        var outcome = await Delete(userId);

        outcome.Result.Should().Be(AccountDeletionResult.Completed);
        outcome.Blockers.Should().BeEmpty();
        order["status"].Should().Be("cancelled");
        order["cancelReason"].Should().Be("account_deleted");
        _repo.Count(nameof(IAccountDeletionRepository.TryCancelUnpaidOrderAsync)).Should().Be(1);
        _repo.Count(nameof(IAccountDeletionRepository.TryCancelRequestAsync)).Should().Be(0);
    }

    [Theory]
    [InlineData("pending_payment")]
    [InlineData("payment_failed")]
    public async Task AnOrderWithAVerifiedPayment_IsNeverCancelledByTheDeletion(string status)
    {
        AddUser(FarmerId, "farmer");
        var order = AddRequest("order-paid", status);
        order["paymentVerifiedAt"] = "2026-11-01T08:00:00Z";

        await Delete(FarmerId);

        order["status"].Should().Be(status);
        _repo.Count(nameof(IAccountDeletionRepository.TryCancelUnpaidOrderAsync)).Should().Be(0);
        _repo.Count(nameof(IAccountDeletionRepository.TryCancelRequestAsync)).Should().Be(0);
    }

    [Theory]
    [InlineData("pending_payment", null, true)]
    [InlineData("payment_failed", null, true)]
    [InlineData("payment_failed", "cbeTransactionId", true)]
    [InlineData("pending_payment", "telebirrMerchOrderId", true)]
    [InlineData("pending_payment", "paymentVerifiedAt", false)]
    [InlineData("payment_failed", "paymentVerifiedAt", false)]
    [InlineData("payment_failed", "escrowId", false)]
    [InlineData("payment_submitted", null, false)]
    [InlineData("funded", null, false)]
    [InlineData("accepted", null, false)]
    [InlineData("created", null, false)]
    [InlineData("settled", null, false)]
    public void ARowIsLegacyUnpaid_OnlyBeforeAnyMoneyWasTaken(string status, string? mark, bool unpaid)
    {
        var order = new Dictionary<string, object> { ["orderId"] = "o", ["status"] = status };
        if (mark != null)
        {
            order[mark] = "x";
        }

        LiteRequests.IsLegacyUnpaidOrder(order).Should().Be(unpaid);
    }
}
