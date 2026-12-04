using System.Globalization;
using System.Text.Json;
using Amazon.DynamoDBv2;
using Amazon.DynamoDBv2.Model;
using NSubstitute;
using NSubstitute.ExceptionExtensions;
using WeredaConnect.Server.Data;
using WeredaConnect.Server.Helpers;
using WeredaConnect.Server.Models;
using WeredaConnect.Server.Services;
using Xunit;

namespace WeredaConnect.Server.Tests.Services;

public class EscrowServiceTests
{
    private readonly IEscrowRepository _mockEscrowRepo;
    private readonly IEscrowAuditRepository _mockAuditRepo;
    private readonly IEscrowIdempotencyRepository _mockIdempotencyRepo;
    private readonly ITelebirrGateway _mockTelebirrGateway;
    private readonly IUserRepository _mockUserRepo;
    private readonly EscrowService _service;

    private const string BuyerId = "buyer-456";
    private const string FarmerId = "farmer-123";
    private const string DeliveryId = "delivery-001";

    public EscrowServiceTests()
    {
        _mockEscrowRepo = Substitute.For<IEscrowRepository>();
        _mockAuditRepo = Substitute.For<IEscrowAuditRepository>();
        _mockIdempotencyRepo = Substitute.For<IEscrowIdempotencyRepository>();
        _mockTelebirrGateway = Substitute.For<ITelebirrGateway>();

        // Default: Telebirr succeeds
        _mockTelebirrGateway.HoldFundsAsync(Arg.Any<HoldFundsRequest>())
            .Returns(new HoldFundsResponse { Success = true, TelebirrRef = "MOCK-HOLD-REF" });
        _mockTelebirrGateway.ReleaseFundsAsync(Arg.Any<ReleaseFundsRequest>())
            .Returns(new ReleaseFundsResponse { Success = true, TelebirrRef = "MOCK-RELEASE-REF" });
        _mockTelebirrGateway.RefundFundsAsync(Arg.Any<RefundFundsRequest>())
            .Returns(new RefundFundsResponse { Success = true, TelebirrRef = "MOCK-REFUND-REF" });

        // Default: idempotency store succeeds (no duplicate)
        _mockIdempotencyRepo.StoreAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string?>())
            .Returns(true);

        // Default: settlement lock is acquired (the release/refund happy path).
        _mockEscrowRepo
            .TryAcquireSettlementLockAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>())
            .Returns(true);

        // Default users: valid, phone-verified, Fayda-verified buyer + farmer so the standard
        // (high-value) initiate flow passes user + Fayda validation. Individual tests override
        // by constructing their own service via CreateServiceWithUserRepo.
        _mockUserRepo = Substitute.For<IUserRepository>();
        _mockUserRepo.GetUserByIdAsync(BuyerId).Returns(MakeVerifiedUser(BuyerId, "buyer"));
        _mockUserRepo.GetUserByIdAsync(FarmerId).Returns(MakeVerifiedUser(FarmerId, "farmer"));

        _service = new EscrowService(
            _mockEscrowRepo, _mockAuditRepo, _mockIdempotencyRepo, _mockTelebirrGateway, _mockUserRepo);
    }

    /// <summary>Build a phone- and Fayda-verified user with the given role.</summary>
    private static UserDto MakeVerifiedUser(string userId, string role) => new()
    {
        UserId = userId,
        PhoneNumber = "+251900000000",
        Role = role,
        Woreda = "test-woreda",
        IsPhoneVerified = true,
        FaydaVerified = true,
        FaydaId = $"FAYDA-{userId}",
        CreatedAt = "2026-02-17T10:00:00.0000000Z",
        UpdatedAt = "2026-02-17T10:00:00.0000000Z",
        Version = 1
    };

    /// <summary>Build a phone-verified but NOT Fayda-verified user with the given role.</summary>
    private static UserDto MakeUnverifiedFaydaUser(string userId, string role) => new()
    {
        UserId = userId,
        PhoneNumber = "+251900000000",
        Role = role,
        Woreda = "test-woreda",
        IsPhoneVerified = true,
        FaydaVerified = false,
        CreatedAt = "2026-02-17T10:00:00.0000000Z",
        UpdatedAt = "2026-02-17T10:00:00.0000000Z",
        Version = 1
    };

    /// <summary>
    /// Helper to create an EscrowService with IUserRepository for Fayda and role-verification tests.
    /// </summary>
    private EscrowService CreateServiceWithUserRepo(IUserRepository userRepo)
    {
        return new EscrowService(
            _mockEscrowRepo, _mockAuditRepo, _mockIdempotencyRepo, _mockTelebirrGateway, userRepo);
    }

    /// <summary>
    /// Helper to create a UserDto with the admin role for role-verification tests.
    /// </summary>
    private static UserDto MakeAdminUser(string userId) => new()
    {
        UserId = userId,
        PhoneNumber = "+251900000000",
        Role = "admin",
        Woreda = "test-woreda",
        IsPhoneVerified = true,
        CreatedAt = "2026-02-17T10:00:00.0000000Z",
        UpdatedAt = "2026-02-17T10:00:00.0000000Z",
        Version = 1
    };

    private static InitiateEscrowRequest MakeInitiateRequest(
        decimal amount = 15_000m,
        string buyerId = BuyerId,
        string farmerId = FarmerId,
        string currency = "ETB",
        string? idempotencyKey = null)
    {
        return new InitiateEscrowRequest
        {
            DeliveryId = DeliveryId,
            BuyerId = buyerId,
            FarmerId = farmerId,
            Amount = amount,
            Currency = currency,
            IdempotencyKey = idempotencyKey ?? $"{buyerId}:{DeliveryId}:initiate:1708084800000"
        };
    }

    private static Dictionary<string, object> MakeEscrowItem(
        string escrowId = "escrow-001",
        string status = "escrowed",
        decimal amount = 15_000m,
        decimal commission = 375m,
        decimal farmerPayout = 14_625m,
        string buyerId = BuyerId,
        string farmerId = FarmerId)
    {
        return new Dictionary<string, object>
        {
            { "escrowId", escrowId },
            { "deliveryId", DeliveryId },
            { "buyerId", buyerId },
            { "farmerId", farmerId },
            { "amount", amount },
            { "commission", commission },
            { "commissionRate", 0.025m },
            { "farmerPayout", farmerPayout },
            { "currency", "ETB" },
            { "status", status },
            { "telebirrRef", "MOCK-HOLD-REF" },
            { "telebirrHoldRef", "MOCK-HOLD-REF" },
            { "buyerFaydaVerified", false },
            { "farmerFaydaVerified", false },
            { "createdAt", "2026-02-17T10:00:00.0000000Z" },
            { "updatedAt", "2026-02-17T10:00:00.0000000Z" },
            { "expiresAt", "2026-02-24T10:00:00.0000000Z" },
            { "version", 1 }
        };
    }

    // ──────────────────────────────────────────────
    // InitiateAsync
    // ──────────────────────────────────────────────

    [Fact]
    public async Task InitiateAsync_Success_ReturnsEscrowedResponse()
    {
        var request = MakeInitiateRequest();

        var result = await _service.InitiateAsync(request, BuyerId);

        Assert.True(result.IsSuccess);
        Assert.Equal("escrowed", result.Value!.Status);
        Assert.Equal(15_000m, result.Value.Amount);
        Assert.Equal(375m, result.Value.Commission);
        Assert.Equal(14_625m, result.Value.FarmerPayout);
        Assert.Equal("ETB", result.Value.Currency);
        Assert.Equal("MOCK-HOLD-REF", result.Value.TelebirrRef);
        Assert.False(result.IsDuplicate);
        // SIM-29: the hold write leaves the version to the repository's ADD (1 at create, 2 once held).
        await _mockEscrowRepo.Received(1).UpdateStatusAsync(Arg.Any<string>(), Arg.Any<string>(), "escrowed", "initiated",
            Arg.Is<Dictionary<string, object>>(f => f.ContainsKey("telebirrHoldRef") && !f.ContainsKey("version")));
    }

    [Fact]
    public async Task InitiateAsync_Success_StoresIdempotencyBeforeTelebirr()
    {
        var request = MakeInitiateRequest();

        await _service.InitiateAsync(request, BuyerId);

        await _mockIdempotencyRepo.Received(1).StoreAsync(
            request.IdempotencyKey, Arg.Any<string>(), "processing");
    }

    [Fact]
    public async Task InitiateAsync_Success_CreatesAuditEntries()
    {
        var request = MakeInitiateRequest();

        await _service.InitiateAsync(request, BuyerId);

        // initiate + hold_success = 2 audit entries
        await _mockAuditRepo.Received(2).AppendAsync(Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task InitiateAsync_LiveTelebirr_Returns422Escrow039BeforeAnyWrite()
    {
        // FUP-36: live Telebirr refuses this path's merch_order_id (the client idempotency key),
        // so the server refuses first and leaves nothing behind.
        _mockTelebirrGateway.IsLiveTelebirr.Returns(true);
        var request = MakeInitiateRequest();

        var result = await _service.InitiateAsync(request, BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal(422, result.Error!.HttpStatus);
        Assert.Equal("ESCROW_039", result.Error.Code);
        // Before any read as well: a replayed idempotency key gets the 422, never the cached 200.
        await _mockIdempotencyRepo.DidNotReceive().GetAsync(Arg.Any<string>());
        await _mockEscrowRepo.DidNotReceive().GetByDeliveryIdAsync(Arg.Any<string>());
        await _mockIdempotencyRepo.DidNotReceive().StoreAsync(
            Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string?>());
        await _mockEscrowRepo.DidNotReceive().CreateAsync(Arg.Any<Dictionary<string, object>>());
        await _mockAuditRepo.DidNotReceive().AppendAsync(Arg.Any<Dictionary<string, object>>());
        await _mockTelebirrGateway.DidNotReceive().HoldFundsAsync(Arg.Any<HoldFundsRequest>());
    }

    [Fact]
    public async Task InitiateAsync_HostedCheckoutGatewayNotLive_StillOpensThePayment()
    {
        // The local simulator: a hosted checkout (toPayUrl now, webhook later) that is not live
        // Telebirr. The legacy path keeps working against it (FUP-36).
        _mockTelebirrGateway.SupportsHostedCheckout.Returns(true);
        _mockTelebirrGateway.IsLiveTelebirr.Returns(false);
        _mockTelebirrGateway.HoldFundsAsync(Arg.Any<HoldFundsRequest>()).Returns(new HoldFundsResponse
        {
            Success = true,
            TelebirrRef = "PENDING-WEBHOOK",
            ToPayUrl = "http://127.0.0.1:8790/payment/web/paygate?prepay_id=p1",
            PrepayId = "p1"
        });
        var request = MakeInitiateRequest();

        var result = await _service.InitiateAsync(request, BuyerId);

        Assert.True(result.IsSuccess);
        Assert.Equal("initiated", result.Value!.Status);
        Assert.Equal("http://127.0.0.1:8790/payment/web/paygate?prepay_id=p1", result.Value.ToPayUrl);
        await _mockTelebirrGateway.Received(1).HoldFundsAsync(
            Arg.Is<HoldFundsRequest>(r => r.TransactionRef == request.IdempotencyKey));
    }

    [Fact]
    public async Task InitiateAsync_DuplicateIdempotency_ReturnsCachedResult()
    {
        var request = MakeInitiateRequest();
        var existingEscrow = MakeEscrowItem();

        _mockIdempotencyRepo.GetAsync(request.IdempotencyKey)
            .Returns(new Dictionary<string, object>
            {
                { "escrowId", "escrow-001" },
                { "status", "completed" }
            });
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(existingEscrow);

        var result = await _service.InitiateAsync(request, BuyerId);

        Assert.True(result.IsSuccess);
        Assert.True(result.IsDuplicate);
        Assert.Equal("escrow-001", result.Value!.EscrowId);
    }

    [Fact]
    public async Task InitiateAsync_AmountBelowMin_ReturnsEscrow001()
    {
        var request = MakeInitiateRequest(amount: 50m);

        var result = await _service.InitiateAsync(request, BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_001", result.Error!.Code);
        Assert.Equal(400, result.Error.HttpStatus);
    }

    [Fact]
    public async Task InitiateAsync_AmountAboveMax_ReturnsEscrow001()
    {
        var request = MakeInitiateRequest(amount: 600_000m);

        var result = await _service.InitiateAsync(request, BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_001", result.Error!.Code);
        Assert.Equal(400, result.Error.HttpStatus);
    }

    [Fact]
    public async Task InitiateAsync_WrongCurrency_ReturnsEscrow004()
    {
        var request = MakeInitiateRequest(currency: "USD");

        var result = await _service.InitiateAsync(request, BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_004", result.Error!.Code);
        Assert.Equal(400, result.Error.HttpStatus);
    }

    [Fact]
    public async Task InitiateAsync_SelfTrading_ReturnsError()
    {
        var request = MakeInitiateRequest(buyerId: "same-user", farmerId: "same-user");

        var result = await _service.InitiateAsync(request, "same-user");

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_001", result.Error!.Code);
    }

    [Fact]
    public async Task InitiateAsync_BuyerIdMismatch_ReturnsEscrow006()
    {
        var request = MakeInitiateRequest(buyerId: "buyer-456");

        var result = await _service.InitiateAsync(request, "different-user");

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_006", result.Error!.Code);
        Assert.Equal(403, result.Error.HttpStatus);
    }

    [Fact]
    public async Task InitiateAsync_InvalidIdempotencyKey_ReturnsEscrow003()
    {
        var request = MakeInitiateRequest(idempotencyKey: "bad-key-format");

        var result = await _service.InitiateAsync(request, BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_003", result.Error!.Code);
        Assert.Equal(400, result.Error.HttpStatus);
    }

    [Fact]
    public async Task InitiateAsync_TelebirrHoldFailure_ReturnsEscrow013()
    {
        _mockTelebirrGateway.HoldFundsAsync(Arg.Any<HoldFundsRequest>())
            .Returns(new HoldFundsResponse
            {
                Success = false,
                ErrorCode = "TELEBIRR_HOLD_FAILED",
                ErrorMessage = "Insufficient balance."
            });

        var request = MakeInitiateRequest();

        var result = await _service.InitiateAsync(request, BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_013", result.Error!.Code);
        Assert.Equal(502, result.Error.HttpStatus);
    }

    [Theory]
    [InlineData(15_000, 375)]     // 15000 * 0.025 = 375
    [InlineData(1_000, 25)]       // 1000 * 0.025 = 25
    [InlineData(100_000, 2_500)]  // 100000 * 0.025 = 2500
    public async Task InitiateAsync_CommissionCalculation_Standard(decimal amount, decimal expectedCommission)
    {
        var request = MakeInitiateRequest(amount: amount);

        var result = await _service.InitiateAsync(request, BuyerId);

        Assert.True(result.IsSuccess);
        Assert.Equal(expectedCommission, result.Value!.Commission);
        Assert.Equal(amount - expectedCommission, result.Value.FarmerPayout);
    }

    [Theory]
    [InlineData(100)]  // 100 * 0.025 = 2.5 → floor to 5
    [InlineData(150)]  // 150 * 0.025 = 3.75 → floor to 5
    [InlineData(199)]  // 199 * 0.025 = 4.975 → floor to 5
    public async Task InitiateAsync_CommissionFloor_FiveEtbMinimum(decimal amount)
    {
        var request = MakeInitiateRequest(amount: amount);

        var result = await _service.InitiateAsync(request, BuyerId);

        Assert.True(result.IsSuccess);
        Assert.Equal(5.0m, result.Value!.Commission);
    }

    // ──────────────────────────────────────────────
    // ReleaseAsync
    // ──────────────────────────────────────────────

    [Fact]
    public async Task ReleaseAsync_FromEscrowed_ReturnsCompleted()
    {
        var escrowItem = MakeEscrowItem(status: "escrowed");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        var request = new ReleaseEscrowRequest
        {
            EscrowId = "escrow-001",
            Trigger = "delivery_confirmed",
            DeliveryId = DeliveryId,
            IdempotencyKey = $"system:escrow-001:release:1708171200000"
        };

        var result = await _service.ReleaseAsync(request, "system");

        Assert.True(result.IsSuccess);
        Assert.Equal("completed", result.Value!.Status);
        Assert.Equal(14_625m, result.Value.FarmerPayout);
        Assert.Equal(375m, result.Value.Commission);
    }

    [Fact]
    public async Task ReleaseAsync_WritesNoVersion_TheRepositoryAddsIt()
    {
        // SIM-29: a version computed from the read would go back if a confirmation stamp or a
        // delivery link added to it in between; the released and completed writes leave it to ADD.
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(MakeEscrowItem(status: "escrowed"));
        var written = new List<(string Status, Dictionary<string, object>? Fields)>();
        _mockEscrowRepo.UpdateStatusAsync("escrow-001", Arg.Any<string>(), Arg.Any<string>(),
                Arg.Any<string?>(), Arg.Any<Dictionary<string, object>?>())
            .Returns(Task.CompletedTask)
            .AndDoes(ci => written.Add((ci.ArgAt<string>(2), ci.ArgAt<Dictionary<string, object>?>(4))));

        var result = await _service.ReleaseAsync(new ReleaseEscrowRequest
        {
            EscrowId = "escrow-001",
            Trigger = "delivery_confirmed",
            DeliveryId = DeliveryId,
            IdempotencyKey = "system:escrow-001:release:1708171200001"
        }, "system");

        Assert.True(result.IsSuccess);
        Assert.Equal(new[] { "released", "completed" }, written.Select(w => w.Status));
        Assert.All(written, w => Assert.False(w.Fields!.ContainsKey("version")));
    }

    [Fact]
    public async Task ReleaseAsync_TransientReleasedWriteFailure_RetriesAndCompletes()
    {
        // By the time the 'released' CAS write runs, Telebirr has ALREADY disbursed
        // the funds — a transient DynamoDB failure must be retried, not surfaced,
        // or the escrow is stranded in 'escrowed' with the settlement lock held
        // (a later retry would 409 on the lock with no recovery path).
        var escrowItem = MakeEscrowItem(status: "escrowed");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        var releasedWrites = 0;
        _mockEscrowRepo.UpdateStatusAsync("escrow-001", Arg.Any<string>(), "released",
                Arg.Any<string?>(), Arg.Any<Dictionary<string, object>?>())
            .Returns(_ =>
            {
                releasedWrites++;
                if (releasedWrites == 1)
                {
                    throw new InvalidOperationException("transient DynamoDB failure");
                }
                return Task.CompletedTask;
            });

        var request = new ReleaseEscrowRequest
        {
            EscrowId = "escrow-001",
            Trigger = "delivery_confirmed",
            DeliveryId = DeliveryId,
            IdempotencyKey = "system:escrow-001:release:1708171200000"
        };

        var result = await _service.ReleaseAsync(request, "system");

        Assert.True(result.IsSuccess);
        Assert.Equal("completed", result.Value!.Status);
        Assert.Equal(2, releasedWrites); // first attempt failed, retry succeeded
        // The retry is a plain DB write — funds must NOT be disbursed again.
        await _mockTelebirrGateway.Received(1).ReleaseFundsAsync(Arg.Any<ReleaseFundsRequest>());
    }

    [Fact]
    public async Task ReleaseAsync_ReleasedWriteCasFailure_SurfacesWithoutRetry()
    {
        // A CAS failure on the 'released' write means the escrow state genuinely
        // moved under us — retrying can never succeed and would only mask the
        // anomaly, so it must surface immediately (one attempt, no retry loop).
        var escrowItem = MakeEscrowItem(status: "escrowed");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        var releasedWrites = 0;
        _mockEscrowRepo.UpdateStatusAsync("escrow-001", Arg.Any<string>(), "released",
                Arg.Any<string?>(), Arg.Any<Dictionary<string, object>?>())
            .Returns<Task>(_ =>
            {
                releasedWrites++;
                throw new ConditionalCheckFailedException("escrow state moved");
            });

        var request = new ReleaseEscrowRequest
        {
            EscrowId = "escrow-001",
            Trigger = "delivery_confirmed",
            DeliveryId = DeliveryId,
            IdempotencyKey = "system:escrow-001:release:1708171200000"
        };

        await Assert.ThrowsAsync<ConditionalCheckFailedException>(
            () => _service.ReleaseAsync(request, "system"));
        Assert.Equal(1, releasedWrites);
    }

    private static Dictionary<string, object> MakeResolvedDispute(string resolution)
    {
        var item = MakeEscrowItem(status: "dispute_resolved");
        item["disputeId"] = "dispute-1";
        item["disputedBy"] = BuyerId;
        item["disputeResolution"] = resolution;
        item["disputeResolvedAt"] = "2026-02-19T10:00:00.0000000Z";
        return item;
    }

    private EscrowService CreateResolverService()
    {
        var mockUserRepo = Substitute.For<IUserRepository>();
        mockUserRepo.GetUserByIdAsync("resolver").Returns(MakeAdminUser("resolver"));
        mockUserRepo.GetUserByIdAsync(FarmerId).Returns(MakeVerifiedUser(FarmerId, "farmer"));
        mockUserRepo.GetUserByIdAsync(BuyerId).Returns(MakeVerifiedUser(BuyerId, "buyer"));
        return CreateServiceWithUserRepo(mockUserRepo);
    }

    private static ReleaseEscrowRequest DisputeReleaseRequest() => new()
    {
        EscrowId = "escrow-001",
        Trigger = "dispute_resolved",
        DeliveryId = DeliveryId,
        IdempotencyKey = $"system:escrow-001:release:1708171200000"
    };

    private static RefundEscrowRequest DisputeRefundRequest() => new()
    {
        EscrowId = "escrow-001",
        Trigger = "dispute_resolved",
        Reason = "Buyer wins.",
        IdempotencyKey = $"admin:escrow-001:refund:1708257600000"
    };

    [Fact]
    public async Task ReleaseAsync_FromResolvedDispute_FarmerWins_ReturnsCompleted()
    {
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(MakeResolvedDispute("farmer_wins"));

        var result = await CreateResolverService().ReleaseAsync(DisputeReleaseRequest(), "resolver", role: "admin");

        Assert.True(result.IsSuccess);
        Assert.Equal("completed", result.Value!.Status);
        // ESC-03: the lock is a CAS on the status the service validated.
        await _mockEscrowRepo.Received(1).TryAcquireSettlementLockAsync(
            "escrow-001", Arg.Any<string>(), "release", "dispute_resolved");
        await _mockEscrowRepo.Received(1).UpdateStatusAsync(
            "escrow-001", Arg.Any<string>(), "released", "dispute_resolved", Arg.Any<Dictionary<string, object>?>());
    }

    [Fact]
    public async Task ReleaseAsync_FromDisputed_IsRefusedUntilAVerdictIsRecorded()
    {
        // ESC-03 (D4): a dispute settles only through a recorded verdict.
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(MakeEscrowItem(status: "disputed"));

        var result = await CreateResolverService().ReleaseAsync(DisputeReleaseRequest(), "resolver", role: "admin");

        Assert.False(result.IsSuccess);
        Assert.Equal(422, result.Error!.HttpStatus);
        Assert.Equal("ESCROW_INVALID_TRANSITION", result.Error.Code);
        Assert.Contains("Record the verdict first", result.Error.Message);
        await _mockEscrowRepo.DidNotReceive().TryAcquireSettlementLockAsync(
            Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>());
        await _mockTelebirrGateway.DidNotReceive().ReleaseFundsAsync(Arg.Any<ReleaseFundsRequest>());
    }

    [Fact]
    public async Task ReleaseAsync_BuyerWinsVerdict_IsRefused_NoLockNoGateway()
    {
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(MakeResolvedDispute("buyer_wins"));

        var result = await CreateResolverService().ReleaseAsync(DisputeReleaseRequest(), "resolver", role: "admin");

        Assert.Equal(422, result.Error!.HttpStatus);
        Assert.Equal("ESCROW_INVALID_TRANSITION", result.Error.Code);
        Assert.Contains("can only be refunded", result.Error.Message);
        await _mockEscrowRepo.DidNotReceive().TryAcquireSettlementLockAsync(
            Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>());
        await _mockIdempotencyRepo.DidNotReceive().StoreAsync(
            Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string?>());
        await _mockTelebirrGateway.DidNotReceive().ReleaseFundsAsync(Arg.Any<ReleaseFundsRequest>());
    }

    [Fact]
    public async Task RefundAsync_FarmerWinsVerdict_IsRefused_NoLockNoGateway()
    {
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(MakeResolvedDispute("farmer_wins"));

        var result = await CreateResolverService().RefundAsync(DisputeRefundRequest(), "resolver", role: "admin");

        Assert.Equal(422, result.Error!.HttpStatus);
        Assert.Contains("can only be released", result.Error.Message);
        await _mockEscrowRepo.DidNotReceive().TryAcquireSettlementLockAsync(
            Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>());
        await _mockTelebirrGateway.DidNotReceive().RefundFundsAsync(Arg.Any<RefundFundsRequest>());
    }

    [Theory]
    [InlineData("release")]
    [InlineData("refund")]
    public async Task LegacyVerdictWithoutDirection_MayBeSettledEitherWay(string op)
    {
        // A partial_refund recorded before ESC-03 has no automatic leg; the admin settles it.
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(MakeResolvedDispute("partial_refund"));
        var service = CreateResolverService();

        var ok = op == "release"
            ? (await service.ReleaseAsync(DisputeReleaseRequest(), "resolver", role: "admin")).IsSuccess
            : (await service.RefundAsync(DisputeRefundRequest(), "resolver", role: "admin")).IsSuccess;

        Assert.True(ok);
        await _mockEscrowRepo.Received(1).TryAcquireSettlementLockAsync(
            "escrow-001", Arg.Any<string>(), op, "dispute_resolved");
    }

    [Fact]
    public async Task ReleaseAsync_ResolvedDispute_MirrorsTheOrderBeforeTheLock()
    {
        // ESC-03 (D5): the settlement repairs the order leg the verdict could not write.
        var orderRepo = Substitute.For<IOrderRepository>();
        orderRepo.GetByIdAsync("order-1", true).Returns(new Dictionary<string, object>
        {
            { "orderId", "order-1" }, { "status", "disputed" }, { "version", 4 }
        });
        orderRepo.UpdateAsync("order-1", Arg.Any<Dictionary<string, object>>(), 4)
            .Returns(AuthResult<Dictionary<string, object>>.Success(new Dictionary<string, object>
            {
                { "orderId", "order-1" }, { "status", "dispute_resolved" }, { "version", 5 }
            }));
        var userRepo = Substitute.For<IUserRepository>();
        userRepo.GetUserByIdAsync(FarmerId).Returns(MakeVerifiedUser(FarmerId, "farmer"));
        var txAudit = Substitute.For<ITransactionAuditRepository>();
        var service = new EscrowService(_mockEscrowRepo, _mockAuditRepo, _mockIdempotencyRepo, _mockTelebirrGateway,
            userRepo, orderRepo, transactionAuditRepo: txAudit);
        var escrow = MakeResolvedDispute("farmer_wins");
        escrow["orderId"] = "order-1";
        escrow.Remove("deliveryId");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrow);

        var result = await service.ReleaseAsync(DisputeReleaseRequest(), "system");

        Assert.True(result.IsSuccess);
        Received.InOrder(() =>
        {
            orderRepo.UpdateAsync("order-1",
                Arg.Is<Dictionary<string, object>>(d => d["status"].ToString() == "dispute_resolved"), 4);
            _mockEscrowRepo.TryAcquireSettlementLockAsync("escrow-001", Arg.Any<string>(), "release", "dispute_resolved");
        });
        await txAudit.Received(1).AppendAsync(Arg.Is<Dictionary<string, object>>(e =>
            e["action"].ToString() == "dispute_resolved" && e["entityType"].ToString() == "order"
            && e["actor"].ToString() == "system" && e["metadata"].ToString() == "resolution=farmer_wins"));
    }

    [Theory]
    [InlineData("farmer_wins", "release")]
    [InlineData("buyer_wins", "refund")]
    public async Task ResolvedDispute_OrderThatCannotFollow_IsNotSettled_AlarmedAndAuditedOnce(
        string resolution, string op)
    {
        // A dispute raised before delivery: the order is still in transit. Settling would pay
        // the farmer before delivery, or refund the buyer and leave the order live.
        var orderRepo = Substitute.For<IOrderRepository>();
        orderRepo.GetByIdAsync("order-1", true).Returns(new Dictionary<string, object>
        {
            { "orderId", "order-1" }, { "status", "in_transit" }, { "version", 4 }
        });
        var userRepo = Substitute.For<IUserRepository>();
        userRepo.GetUserByIdAsync(FarmerId).Returns(MakeVerifiedUser(FarmerId, "farmer"));
        var alarms = new List<string>();
        var service = new EscrowService(_mockEscrowRepo, _mockAuditRepo, _mockIdempotencyRepo, _mockTelebirrGateway,
            userRepo, orderRepo)
        { AlarmLog = alarms.Add };
        var escrow = MakeResolvedDispute(resolution);
        escrow["orderId"] = "order-1";
        escrow.Remove("deliveryId");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrow);

        // Two hourly sweeps on the same day.
        for (var run = 0; run < 2; run++)
        {
            var error = op == "release"
                ? (await service.ReleaseAsync(DisputeReleaseRequest(), "system")).Error
                : (await service.RefundAsync(DisputeRefundRequest(), "system")).Error;
            Assert.Equal(422, error!.HttpStatus);
            Assert.Equal("ESCROW_INVALID_TRANSITION", error.Code);
            Assert.Contains("order:mismatch:in_transit", error.Message);
        }

        await _mockEscrowRepo.DidNotReceive().TryAcquireSettlementLockAsync(
            Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>());
        await _mockTelebirrGateway.DidNotReceive().ReleaseFundsAsync(Arg.Any<ReleaseFundsRequest>());
        await _mockTelebirrGateway.DidNotReceive().RefundFundsAsync(Arg.Any<RefundFundsRequest>());
        await orderRepo.DidNotReceive().UpdateAsync(
            Arg.Any<string>(), Arg.Any<Dictionary<string, object>>(), Arg.Any<int>());
        Assert.Equal(2, alarms.Count);
        Assert.All(alarms, line => Assert.Equal(
            $"DISPUTE_VERDICT_ORDER_MISMATCH escrowId=escrow-001 op={op} legs=order:mismatch:in-transit", line));
        // Both runs aim at the same deterministic key (the verdict time plus one tick), so the
        // conditional put keeps one row, sorted right after the verdict.
        var dayKey = "2026-02-19T10:00:00.0000001Z";
        await _mockAuditRepo.Received(2).AppendIfAbsentAsync(Arg.Is<Dictionary<string, object>>(e =>
            e["action"].ToString() == "dispute_verdict_mismatch"
            && e["timestamp"].ToString() == dayKey
            && e["auditId"].ToString() == EscrowAuditRepository.DeterministicAuditId("dispute_verdict_mismatch", dayKey)
            && e["metadata"].ToString()!.StartsWith($"legs=order:mismatch:in_transit;op={op};at=")));
        await _mockAuditRepo.DidNotReceive().AppendAsync(Arg.Is<Dictionary<string, object>>(e =>
            e["action"].ToString()!.StartsWith("dispute_verdict")));
    }

    [Theory]
    [InlineData("wait_for_delivery", "in_transit", false)]
    [InlineData(null, "in_transit", true)]
    [InlineData("wait_for_delivery", "cancelled", true)]
    public async Task ResolvedDispute_ARecordedWaitForDelivery_IsRefusedButNotAlarmed(
        string? disposition, string orderStatus, bool alarmed)
    {
        // FUP-16: an admin's explicit wait would otherwise keep the mismatch alarm in ALARM for days
        // and hide a verdict that is really stuck. A wait whose order moved somewhere it cannot
        // follow (cancelled) is stuck, so it alarms again.
        var orderRepo = Substitute.For<IOrderRepository>();
        orderRepo.GetByIdAsync("order-1", true).Returns(new Dictionary<string, object>
        {
            { "orderId", "order-1" }, { "status", orderStatus }, { "version", 4 }
        });
        var userRepo = Substitute.For<IUserRepository>();
        userRepo.GetUserByIdAsync(FarmerId).Returns(MakeVerifiedUser(FarmerId, "farmer"));
        var alarms = new List<string>();
        var service = new EscrowService(_mockEscrowRepo, _mockAuditRepo, _mockIdempotencyRepo, _mockTelebirrGateway,
            userRepo, orderRepo)
        { AlarmLog = alarms.Add };
        var escrow = MakeResolvedDispute("farmer_wins");
        escrow["orderId"] = "order-1";
        escrow.Remove("deliveryId");
        if (disposition != null)
        {
            escrow["disputeDisposition"] = disposition;
            // FUP-64: a day old, well inside the week before a wait alarms again.
            escrow["disputeDispositionAt"] = DateTime.UtcNow.AddDays(-1).ToString("o");
        }

        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrow);

        var error = (await service.ReleaseAsync(DisputeReleaseRequest(), "system")).Error;

        Assert.Equal(422, error!.HttpStatus);
        Assert.Equal("ESCROW_INVALID_TRANSITION", error.Code);
        await _mockTelebirrGateway.DidNotReceive().ReleaseFundsAsync(Arg.Any<ReleaseFundsRequest>());
        Assert.Equal(alarmed, alarms.Any(l => l.StartsWith("DISPUTE_VERDICT_ORDER_MISMATCH escrowId=escrow-001 op=release")));
        Assert.DoesNotContain(alarms, l => l.StartsWith("DISPUTE_VERDICT_WAIT_OVERDUE"));
        await _mockEscrowRepo.DidNotReceive().TryMarkDisputeWaitOverdueLoggedAsync(
            Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>());
        // Audited once either way, so the admin timeline shows why the money waits.
        await _mockAuditRepo.Received(1).AppendIfAbsentAsync(Arg.Is<Dictionary<string, object>>(e =>
            e["action"].ToString() == "dispute_verdict_mismatch"));
    }

    [Theory]
    [InlineData(8, "8")]
    [InlineData(7, "7")]
    [InlineData(null, "unknown")]
    public async Task ResolvedDispute_AWaitForDeliveryOlderThanAWeek_AlarmsOnItsOwnToken(int? daysAgo, string ageDays)
    {
        // FUP-64: a recorded wait whose delivery never comes alarms again after seven days, on its own token, so
        // the mismatch alarm still tells a really stuck verdict apart. A choice time that cannot be read alarms too.
        var orderRepo = Substitute.For<IOrderRepository>();
        orderRepo.GetByIdAsync("order-1", true).Returns(new Dictionary<string, object>
        {
            { "orderId", "order-1" }, { "status", "in_transit" }, { "version", 4 }
        });
        var alarms = new List<string>();
        var service = new EscrowService(_mockEscrowRepo, _mockAuditRepo, _mockIdempotencyRepo, _mockTelebirrGateway,
            _mockUserRepo, orderRepo)
        { AlarmLog = alarms.Add };
        var escrow = MakeResolvedDispute("farmer_wins");
        escrow["orderId"] = "order-1";
        escrow.Remove("deliveryId");
        escrow["disputeDisposition"] = "wait_for_delivery";
        if (daysAgo is { } days)
        {
            escrow["disputeDispositionAt"] = DateTime.UtcNow.AddDays(-days).AddMinutes(-5).ToString("o");
        }
        else
        {
            escrow["disputeDispositionAt"] = "not-a-time";
            escrow["disputeResolvedAt"] = "not-a-time";
        }

        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrow);

        var error = (await service.ReleaseAsync(DisputeReleaseRequest(), "system")).Error;

        Assert.Equal(422, error!.HttpStatus);
        await _mockTelebirrGateway.DidNotReceive().ReleaseFundsAsync(Arg.Any<ReleaseFundsRequest>());
        Assert.Equal(
            $"DISPUTE_VERDICT_WAIT_OVERDUE escrowId=escrow-001 op=release ageDays={ageDays} legs=order:mismatch:in-transit",
            Assert.Single(alarms));
    }

    // ===== FUP-467: the edge-triggered DISPUTE_VERDICT_WAIT_NEWLY_OVERDUE line, once per recorded wait =====

    private (EscrowService Service, List<string> Alarms, Dictionary<string, object> Escrow) OverdueWaitService(
        string resolution, string? dispositionAt)
    {
        var orderRepo = Substitute.For<IOrderRepository>();
        orderRepo.GetByIdAsync("order-1", true).Returns(new Dictionary<string, object>
        {
            { "orderId", "order-1" }, { "status", "in_transit" }, { "version", 4 }
        });
        var userRepo = Substitute.For<IUserRepository>();
        userRepo.GetUserByIdAsync("resolver").Returns(MakeAdminUser("resolver"));
        userRepo.GetUserByIdAsync(FarmerId).Returns(MakeVerifiedUser(FarmerId, "farmer"));
        userRepo.GetUserByIdAsync(BuyerId).Returns(MakeVerifiedUser(BuyerId, "buyer"));
        var alarms = new List<string>();
        var service = new EscrowService(_mockEscrowRepo, _mockAuditRepo, _mockIdempotencyRepo, _mockTelebirrGateway,
            userRepo, orderRepo)
        { AlarmLog = alarms.Add };
        var escrow = MakeResolvedDispute(resolution);
        escrow["orderId"] = "order-1";
        escrow.Remove("deliveryId");
        escrow["disputeDisposition"] = "wait_for_delivery";
        if (dispositionAt != null)
        {
            escrow["disputeDispositionAt"] = dispositionAt;
        }

        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrow);
        return (service, alarms, escrow);
    }

    [Fact]
    public async Task ResolvedDispute_TheSweepsFirstReportOfAnOverdueWait_MarksTheEscrow_AndLogsTheNewlyOverdueLine()
    {
        // A recorded wait is only ever a farmer_wins verdict (IsRecordedWaitAsync), so only a release reaches it.
        var dispositionAt = DateTime.UtcNow.AddDays(-8).AddMinutes(-5).ToString("o");
        var (service, alarms, escrow) = OverdueWaitService("farmer_wins", dispositionAt);
        _mockEscrowRepo.TryMarkDisputeWaitOverdueLoggedAsync("escrow-001", (string)escrow["createdAt"], dispositionAt)
            .Returns(true);

        var error = (await service.ReleaseAsync(DisputeReleaseRequest(), "system")).Error;

        Assert.Equal(422, error!.HttpStatus);
        Assert.Equal(2, alarms.Count);
        Assert.Equal("DISPUTE_VERDICT_WAIT_OVERDUE escrowId=escrow-001 op=release ageDays=8 legs=order:mismatch:in-transit",
            alarms[0]);
        // The same fields as the level line, on the edge token.
        Assert.Equal(alarms[0].Replace("DISPUTE_VERDICT_WAIT_OVERDUE", "DISPUTE_VERDICT_WAIT_NEWLY_OVERDUE"), alarms[1]);
        await _mockEscrowRepo.Received(1).TryMarkDisputeWaitOverdueLoggedAsync("escrow-001", Arg.Any<string>(), dispositionAt);
    }

    [Fact]
    public async Task ResolvedDispute_AnAdminsCallOnAnOverdueWait_KeepsTheLevelLine_ButNeverWritesTheMarker()
    {
        // FUP-467: the admin's call runs in the escrow Lambda, where no filter reads the line. Its marker would
        // swallow the sweep's announcement, so only the system's call writes it.
        var (service, alarms, _) = OverdueWaitService("farmer_wins", DateTime.UtcNow.AddDays(-9).ToString("o"));
        _mockEscrowRepo.TryMarkDisputeWaitOverdueLoggedAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>())
            .Returns(true);

        var error = (await service.ReleaseAsync(DisputeReleaseRequest(), "resolver", role: "admin")).Error;

        Assert.Equal(422, error!.HttpStatus);
        Assert.StartsWith("DISPUTE_VERDICT_WAIT_OVERDUE escrowId=escrow-001 op=release ageDays=9", Assert.Single(alarms));
        await _mockEscrowRepo.DidNotReceive().TryMarkDisputeWaitOverdueLoggedAsync(
            Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>());
    }

    [Fact]
    public async Task ResolvedDispute_AnOverdueWaitAlreadyMarked_KeepsTheLevelLine_WithoutAWriteOrAnEdgeLine()
    {
        var dispositionAt = DateTime.UtcNow.AddDays(-10).ToString("o");
        var (service, alarms, escrow) = OverdueWaitService("farmer_wins", dispositionAt);
        escrow["disputeWaitOverdueLoggedFor"] = dispositionAt;

        await service.ReleaseAsync(DisputeReleaseRequest(), "system");

        Assert.StartsWith("DISPUTE_VERDICT_WAIT_OVERDUE escrowId=escrow-001", Assert.Single(alarms));
        await _mockEscrowRepo.DidNotReceive().TryMarkDisputeWaitOverdueLoggedAsync(
            Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>());
    }

    [Fact]
    public async Task ResolvedDispute_AWaitRecordedAfterAnotherChoice_IsAnnouncedAgain()
    {
        // The marker names an earlier wait; the admin recorded another choice and then the wait again (a new
        // disputeDispositionAt), so this wait is new. Sending the same wait again is a replay and keeps its time.
        var dispositionAt = DateTime.UtcNow.AddDays(-8).ToString("o");
        var (service, alarms, escrow) = OverdueWaitService("farmer_wins", dispositionAt);
        escrow["disputeWaitOverdueLoggedFor"] = DateTime.UtcNow.AddDays(-20).ToString("o");
        _mockEscrowRepo.TryMarkDisputeWaitOverdueLoggedAsync("escrow-001", Arg.Any<string>(), dispositionAt).Returns(true);

        await service.ReleaseAsync(DisputeReleaseRequest(), "system");

        Assert.Equal(2, alarms.Count);
        Assert.StartsWith("DISPUTE_VERDICT_WAIT_NEWLY_OVERDUE escrowId=escrow-001", alarms[1]);
    }

    [Fact]
    public async Task ResolvedDispute_AWaitWithoutAChoiceTime_IsKeyedOnTheVerdictTime()
    {
        var (service, alarms, escrow) = OverdueWaitService("farmer_wins", dispositionAt: null);
        _mockEscrowRepo.TryMarkDisputeWaitOverdueLoggedAsync(
                "escrow-001", (string)escrow["createdAt"], "2026-02-19T10:00:00.0000000Z")
            .Returns(true);

        await service.ReleaseAsync(DisputeReleaseRequest(), "system");

        Assert.Equal(2, alarms.Count);
        Assert.StartsWith("DISPUTE_VERDICT_WAIT_NEWLY_OVERDUE escrowId=escrow-001 op=release", alarms[1]);
    }

    [Fact]
    public async Task ResolvedDispute_AWaitMarkerWriteThatFails_AnnouncesAnyway()
    {
        var (service, alarms, _) = OverdueWaitService("farmer_wins", DateTime.UtcNow.AddDays(-8).ToString("o"));
        _mockEscrowRepo.TryMarkDisputeWaitOverdueLoggedAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>())
            .ThrowsAsync(new InvalidOperationException("throttled"));

        var error = (await service.ReleaseAsync(DisputeReleaseRequest(), "system")).Error;

        Assert.Equal(422, error!.HttpStatus);
        Assert.Equal(2, alarms.Count);
        Assert.StartsWith("DISPUTE_VERDICT_WAIT_NEWLY_OVERDUE escrowId=escrow-001", alarms[1]);
    }

    private (EscrowService Service, List<string> Alarms, IOrderRepository Orders) SettleAsIsService(
        string resolution, Dictionary<string, object>? order, bool deliveryConfirmed, string? disposition = "settle_as_is")
    {
        var orderRepo = Substitute.For<IOrderRepository>();
        orderRepo.GetByIdAsync("order-1", true).Returns(order);
        var userRepo = Substitute.For<IUserRepository>();
        userRepo.GetUserByIdAsync(FarmerId).Returns(MakeVerifiedUser(FarmerId, "farmer"));
        userRepo.GetUserByIdAsync(BuyerId).Returns(MakeVerifiedUser(BuyerId, "buyer"));
        var alarms = new List<string>();
        var service = new EscrowService(_mockEscrowRepo, _mockAuditRepo, _mockIdempotencyRepo, _mockTelebirrGateway,
            userRepo, orderRepo)
        { AlarmLog = alarms.Add };
        var escrow = MakeResolvedDispute(resolution);
        escrow["orderId"] = "order-1";
        escrow.Remove("deliveryId");
        if (disposition != null)
        {
            escrow["disputeDisposition"] = disposition;
            escrow["disputeDispositionAt"] = "2026-02-20T10:00:00.0000000Z";
        }

        if (deliveryConfirmed)
        {
            escrow["deliveryConfirmedAt"] = "2026-02-18T10:00:00.0000000Z";
        }

        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrow);
        return (service, alarms, orderRepo);
    }

    private static Dictionary<string, object> OrderAt(string status, bool flagged = false)
    {
        var order = new Dictionary<string, object> { { "orderId", "order-1" }, { "status", status }, { "version", 4 } };
        if (flagged)
        {
            // FUP-64: the admin's settle_as_is flagged the order its refund leaves at disbursing or settled.
            order["disputeOverrideAt"] = "2026-02-20T10:00:00.0000000Z";
        }

        return order;
    }

    [Theory]
    [InlineData("farmer_wins", "cancelled", true)]
    [InlineData("buyer_wins", "settled", false)]
    [InlineData("buyer_wins", null, false)]
    public async Task ResolvedDispute_SettleAsIs_SettlesTheVerdictThroughTheUsualPath(
        string resolution, string? orderStatus, bool deliveryConfirmed)
    {
        // FUP-64: no goods disposition fits (an order closed or paid out meanwhile, or a missing order row); the
        // admin recorded settle_as_is, so the money moves as the verdict says and the order is left as it is (a
        // settled order already flagged by the admin's action).
        var (service, alarms, orders) = SettleAsIsService(
            resolution, orderStatus == null ? null : OrderAt(orderStatus, flagged: orderStatus == "settled"), deliveryConfirmed);

        var result = resolution == "farmer_wins"
            ? (await service.ReleaseAsync(DisputeReleaseRequest(), "system")).Error
            : (await service.RefundAsync(DisputeRefundRequest(), "system")).Error;

        Assert.Null(result);
        var op = resolution == "farmer_wins" ? "release" : "refund";
        await _mockEscrowRepo.Received(1).TryAcquireSettlementLockAsync(
            "escrow-001", Arg.Any<string>(), op, "dispute_resolved");
        Assert.DoesNotContain(alarms, l => l.StartsWith("DISPUTE_VERDICT_ORDER_MISMATCH"));
        await _mockAuditRepo.DidNotReceive().AppendIfAbsentAsync(Arg.Is<Dictionary<string, object>>(e =>
            e["action"].ToString() == "dispute_verdict_mismatch"));
        await orders.DidNotReceive().UpdateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>(), Arg.Any<int>());
        await orders.DidNotReceive().TryAdvanceStatusAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>());
    }

    [Theory]
    // A farmer is never paid for goods nothing shows left the farm.
    [InlineData("farmer_wins", "cancelled", false, "settle_as_is")]
    // A farmer_wins whose order shows a payout could pay twice.
    [InlineData("farmer_wins", "settled", true, "settle_as_is")]
    // The legs moved to a case a goods disposition fits: the admin chooses that one instead.
    [InlineData("buyer_wins", "in_transit", false, "settle_as_is")]
    // FUP-64 review: a settled order the admin's action did not flag yet; its contact would stay open after the refund.
    [InlineData("buyer_wins", "settled", false, "settle_as_is")]
    public async Task ResolvedDispute_SettleAsIs_ThatNoLongerFits_IsRefusedAndAlarmed(
        string resolution, string orderStatus, bool deliveryConfirmed, string disposition)
    {
        var (service, alarms, _) = SettleAsIsService(resolution, OrderAt(orderStatus), deliveryConfirmed, disposition);

        var error = resolution == "farmer_wins"
            ? (await service.ReleaseAsync(DisputeReleaseRequest(), "system")).Error
            : (await service.RefundAsync(DisputeRefundRequest(), "system")).Error;

        Assert.Equal(422, error!.HttpStatus);
        Assert.Contains("settle_as_is", error.Message);
        await _mockEscrowRepo.DidNotReceive().TryAcquireSettlementLockAsync(
            Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>());
        Assert.Contains(alarms, l => l.StartsWith("DISPUTE_VERDICT_ORDER_MISMATCH escrowId=escrow-001"));
    }

    [Fact]
    public async Task ResolvedDispute_SettleAsIs_OtherEscrowsUnreadable_FailsClosed_NoLockNoGateway()
    {
        // FUP-64 review: the check that no other escrow of the order paid it out could not be read.
        var (service, alarms, _) = SettleAsIsService("farmer_wins", OrderAt("cancelled"), deliveryConfirmed: true);
        _mockEscrowRepo.QueryByOrderIdAsync("order-1", Arg.Any<int>())
            .ThrowsAsync(new ProvisionedThroughputExceededException("throttled"));

        var error = (await service.ReleaseAsync(DisputeReleaseRequest(), "system")).Error;

        Assert.Equal(503, error!.HttpStatus);
        Assert.Equal("ESCROW_012", error.Code);
        await _mockEscrowRepo.DidNotReceive().TryAcquireSettlementLockAsync(
            Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>());
        Assert.StartsWith("DISPUTE_VERDICT_SETTLEMENT_BLOCKED escrowId=escrow-001 op=release legs=escrows:read:", Assert.Single(alarms));
    }

    [Fact]
    public async Task ResolvedDispute_SettleAsIs_FarmerWins_AnotherEscrowOfTheOrderPaidOut_IsRefused()
    {
        // FUP-64 review: the order shows no payout, but its own escrow was paid out: this one is a second payment,
        // which FUP-41 refunds as a double escrow and never releases.
        var (service, alarms, _) = SettleAsIsService("farmer_wins", OrderAt("cancelled"), deliveryConfirmed: true);
        var paid = MakeEscrowItem(escrowId: "escrow-order-order-1", status: "completed");
        _mockEscrowRepo.GetByIdAsync("escrow-order-order-1", true).Returns(paid);

        var error = (await service.ReleaseAsync(DisputeReleaseRequest(), "system")).Error;

        Assert.Equal(422, error!.HttpStatus);
        await _mockEscrowRepo.DidNotReceive().TryAcquireSettlementLockAsync(
            Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>());
        await _mockTelebirrGateway.DidNotReceive().ReleaseFundsAsync(Arg.Any<ReleaseFundsRequest>());
        Assert.Contains(alarms, l => l.StartsWith("DISPUTE_VERDICT_ORDER_MISMATCH escrowId=escrow-001 op=release"));
    }

    [Theory]
    [InlineData("farmer_wins", "release")]
    [InlineData("buyer_wins", "refund")]
    public async Task ResolvedDispute_OrderReadFails_FailsClosed_NoLockNoGateway(string resolution, string op)
    {
        // A throttled order read must not let the settlement through as "nothing to block".
        var orderRepo = Substitute.For<IOrderRepository>();
        orderRepo.GetByIdAsync("order-1", true).ThrowsAsync(new ProvisionedThroughputExceededException("throttled"));
        var alarms = new List<string>();
        var service = new EscrowService(_mockEscrowRepo, _mockAuditRepo, _mockIdempotencyRepo, _mockTelebirrGateway,
            _mockUserRepo, orderRepo)
        { AlarmLog = alarms.Add };
        var escrow = MakeResolvedDispute(resolution);
        escrow["orderId"] = "order-1";
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrow);

        var error = op == "release"
            ? (await service.ReleaseAsync(DisputeReleaseRequest(), "system")).Error
            : (await service.RefundAsync(DisputeRefundRequest(), "system")).Error;

        Assert.Equal(503, error!.HttpStatus);
        Assert.Equal("ESCROW_012", error.Code);
        await _mockEscrowRepo.DidNotReceive().TryAcquireSettlementLockAsync(
            Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>());
        await _mockTelebirrGateway.DidNotReceive().ReleaseFundsAsync(Arg.Any<ReleaseFundsRequest>());
        await _mockTelebirrGateway.DidNotReceive().RefundFundsAsync(Arg.Any<RefundFundsRequest>());
        // Not the mismatch alarm: the blocked line, which alarms only when it persists.
        // (legs is defanged and cut at 64 characters like every MoneyAlarmLog field)
        Assert.StartsWith(
            $"DISPUTE_VERDICT_SETTLEMENT_BLOCKED escrowId=escrow-001 op={op} legs=order:read:ProvisionedThroughputExceededException.delivery:read:",
            Assert.Single(alarms));
        // One audit row for the admin timeline, at the verdict time plus three ticks.
        await _mockAuditRepo.Received(1).AppendIfAbsentAsync(Arg.Is<Dictionary<string, object>>(e =>
            e["action"].ToString() == "dispute_settlement_blocked"
            && e["timestamp"].ToString() == "2026-02-19T10:00:00.0000003Z"
            && e["metadata"].ToString()!.StartsWith(
                $"legs=order:read:[ProvisionedThroughputExceededException],delivery:read:[ProvisionedThroughputExceededException];op={op};at=")));
    }

    private EscrowService MismatchedRefundService(IOrderRepository orderRepo, ITransactionAuditRepository txAudit)
    {
        orderRepo.GetByIdAsync("order-1", true).Returns(new Dictionary<string, object>
        {
            { "orderId", "order-1" }, { "status", "in_transit" }, { "version", 4 }
        });
        orderRepo.UpdateAsync("order-1", Arg.Any<Dictionary<string, object>>(), 4)
            .Returns(AuthResult<Dictionary<string, object>>.Success(new Dictionary<string, object>()));
        var escrow = MakeResolvedDispute("buyer_wins");
        escrow["orderId"] = "order-1";
        escrow.Remove("deliveryId");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrow);
        return new EscrowService(_mockEscrowRepo, _mockAuditRepo, _mockIdempotencyRepo, _mockTelebirrGateway,
            _mockUserRepo, orderRepo, transactionAuditRepo: txAudit);
    }

    private static RefundEscrowRequest OverrideRequest(string? reason) => new()
    {
        EscrowId = "escrow-001",
        Trigger = "dispute_resolved",
        Reason = reason,
        OverrideOrderMismatch = true,
        IdempotencyKey = $"admin:escrow-001:refund:1708257600001"
    };

    [Fact]
    public async Task RefundAsync_Override_NoLongerSettlesAMismatchedVerdict()
    {
        // FUP-64 (escrow-protocol.md 2.21.0): the goods are in transit and an admin sends the old override. The
        // verdict is refused as any mismatch is (a disposition on the verdict settles it), and nothing is flagged.
        var orderRepo = Substitute.For<IOrderRepository>();
        var txAudit = Substitute.For<ITransactionAuditRepository>();
        var service = MismatchedRefundService(orderRepo, txAudit);

        var result = await service.RefundAsync(OverrideRequest("Truck broke down, goods lost on the road."),
            "admin-7", role: "admin", adminGroupVerified: true);

        Assert.Equal(422, result.Error!.HttpStatus);
        Assert.Equal("ESCROW_INVALID_TRANSITION", result.Error.Code);
        Assert.Contains("record a disposition on the verdict", result.Error.Message);
        await _mockEscrowRepo.DidNotReceive().TryAcquireSettlementLockAsync(
            Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>());
        await _mockTelebirrGateway.DidNotReceive().RefundFundsAsync(Arg.Any<RefundFundsRequest>());
        await _mockAuditRepo.DidNotReceive().AppendAsync(Arg.Is<Dictionary<string, object>>(e =>
            e["action"].ToString() == "dispute_order_mismatch_overridden"));
        await txAudit.DidNotReceive().AppendAsync(Arg.Is<Dictionary<string, object>>(e =>
            e["action"].ToString() == "dispute_mismatch_override"));
        await orderRepo.DidNotReceive().UpdateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>(), Arg.Any<int>());
        await _mockAuditRepo.Received(1).AppendIfAbsentAsync(Arg.Is<Dictionary<string, object>>(e =>
            e["action"].ToString() == "dispute_verdict_mismatch"));
    }

    [Theory]
    [InlineData(false, "Truck broke down, goods lost on the road.", 403, "ESCROW_021")]
    [InlineData(true, "too short", 400, "ESCROW_VALIDATION")]
    [InlineData(true, null, 400, "ESCROW_VALIDATION")]
    public async Task RefundAsync_Override_NeedsTheAdminGroupAndAReason(
        bool adminGroup, string? reason, int status, string code)
    {
        var service = MismatchedRefundService(Substitute.For<IOrderRepository>(), Substitute.For<ITransactionAuditRepository>());

        var result = await service.RefundAsync(OverrideRequest(reason), "admin-7", role: "admin", adminGroupVerified: adminGroup);

        Assert.Equal(status, result.Error!.HttpStatus);
        Assert.Equal(code, result.Error.Code);
        await _mockTelebirrGateway.DidNotReceive().RefundFundsAsync(Arg.Any<RefundFundsRequest>());
    }

    [Fact]
    public async Task RefundAsync_Override_RoleAdminOutsideTheGroup_Returns403()
    {
        // The users-table admin role passes the refund's own admin check; the override still
        // needs the admin group.
        _mockUserRepo.GetUserByIdAsync("admin-7").Returns(MakeAdminUser("admin-7"));
        var service = MismatchedRefundService(Substitute.For<IOrderRepository>(), Substitute.For<ITransactionAuditRepository>());

        var result = await service.RefundAsync(OverrideRequest("Truck broke down, goods lost on the road."),
            "admin-7", role: "admin", adminGroupVerified: false);

        Assert.Equal(403, result.Error!.HttpStatus);
        Assert.Equal("ESCROW_021", result.Error.Code);
        Assert.Contains("override", result.Error.Message);
        await _mockTelebirrGateway.DidNotReceive().RefundFundsAsync(Arg.Any<RefundFundsRequest>());
        await _mockAuditRepo.DidNotReceive().AppendAsync(Arg.Is<Dictionary<string, object>>(e =>
            e["action"].ToString() == "dispute_order_mismatch_overridden"));
    }

    [Theory]
    [InlineData("500")]
    [InlineData("409")]
    [InlineData("throw")]
    [InlineData("restock")]
    public async Task RefundAsync_BuyerWinsBeforePickup_CancelOrRestockNotLanding_FailsClosed(string failure)
    {
        // Cancel-then-refund: the refund never runs ahead of an order cancel (or its stock
        // restore) that did not land; the next sweep retries.
        var orderRepo = Substitute.For<IOrderRepository>();
        orderRepo.GetByIdAsync("order-1", true).Returns(new Dictionary<string, object>
        {
            { "orderId", "order-1" }, { "status", "funded" }, { "version", 2 },
            { "listingId", "listing-1" }, { "quantity", "200" }
        });
        var cancel = orderRepo.UpdateAsync("order-1", Arg.Any<Dictionary<string, object>>(), Arg.Any<int>());
        switch (failure)
        {
            case "throw":
                cancel.ThrowsAsync(new TimeoutException("boom"));
                break;
            case "restock":
                cancel.Returns(AuthResult<Dictionary<string, object>>.Success(new Dictionary<string, object>
                {
                    { "orderId", "order-1" }, { "status", "cancelled" }, { "version", 3 }
                }));
                break;
            default:
                cancel.Returns(AuthResult<Dictionary<string, object>>.Failure(int.Parse(failure), "SYNC_X", "nope"));
                break;
        }

        var crops = Substitute.For<ICropRepository>();
        crops.RestoreStockAsync("listing-1", "order-1", 2.0)
            .Returns(failure == "restock" ? StockRestoreResult.Failed : StockRestoreResult.Restored);
        var alarms = new List<string>();
        var service = new EscrowService(_mockEscrowRepo, _mockAuditRepo, _mockIdempotencyRepo, _mockTelebirrGateway,
            _mockUserRepo, orderRepo, cropRepo: crops)
        { AlarmLog = alarms.Add };
        var escrow = MakeResolvedDispute("buyer_wins");
        escrow["orderId"] = "order-1";
        escrow.Remove("deliveryId");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrow);

        var result = await service.RefundAsync(DisputeRefundRequest(), "system");

        Assert.Equal(503, result.Error!.HttpStatus);
        Assert.Equal("ESCROW_012", result.Error.Code);
        await _mockEscrowRepo.DidNotReceive().TryAcquireSettlementLockAsync(
            Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>());
        await _mockTelebirrGateway.DidNotReceive().RefundFundsAsync(Arg.Any<RefundFundsRequest>());
        var line = Assert.Single(alarms);
        Assert.StartsWith("DISPUTE_VERDICT_SETTLEMENT_BLOCKED escrowId=escrow-001 op=refund legs=order:", line);
        Assert.Contains(failure == "restock" ? "restock:conflict" : "cancel:", line);
        await _mockAuditRepo.Received(1).AppendIfAbsentAsync(Arg.Is<Dictionary<string, object>>(e =>
            e["action"].ToString() == "dispute_settlement_blocked"
            && e["timestamp"].ToString() == "2026-02-19T10:00:00.0000003Z"));
    }

    [Fact]
    public async Task RefundAsync_BuyerWinsBeforePickup_CancelsTheOrderThenRefunds()
    {
        var orderRepo = Substitute.For<IOrderRepository>();
        orderRepo.GetByIdAsync("order-1", true).Returns(new Dictionary<string, object>
        {
            { "orderId", "order-1" }, { "status", "funded" }, { "version", 2 },
            { "listingId", "listing-1" }, { "quantity", "200" }
        });
        orderRepo.UpdateAsync("order-1", Arg.Any<Dictionary<string, object>>(), 2)
            .Returns(AuthResult<Dictionary<string, object>>.Success(new Dictionary<string, object>
            {
                { "orderId", "order-1" }, { "status", "cancelled" }, { "version", 3 }
            }));
        var crops = Substitute.For<ICropRepository>();
        crops.RestoreStockAsync("listing-1", "order-1", 2.0).Returns(StockRestoreResult.Restored);
        var service = new EscrowService(_mockEscrowRepo, _mockAuditRepo, _mockIdempotencyRepo, _mockTelebirrGateway,
            _mockUserRepo, orderRepo, cropRepo: crops);
        var escrow = MakeResolvedDispute("buyer_wins");
        escrow["orderId"] = "order-1";
        escrow.Remove("deliveryId");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrow);

        var result = await service.RefundAsync(DisputeRefundRequest(), "system");

        Assert.True(result.IsSuccess);
        Received.InOrder(() =>
        {
            orderRepo.UpdateAsync("order-1", Arg.Is<Dictionary<string, object>>(d => d["status"].ToString() == "cancelled"), 2);
            crops.RestoreStockAsync("listing-1", "order-1", 2.0);
            _mockEscrowRepo.TryAcquireSettlementLockAsync("escrow-001", Arg.Any<string>(), "refund", "dispute_resolved");
            _mockTelebirrGateway.RefundFundsAsync(Arg.Any<RefundFundsRequest>());
        });
    }

    [Fact]
    public async Task RefundAsync_SweepWithoutOverride_StillRefusesTheMismatch()
    {
        var service = MismatchedRefundService(Substitute.For<IOrderRepository>(), Substitute.For<ITransactionAuditRepository>());

        var result = await service.RefundAsync(DisputeRefundRequest(), "system");

        Assert.Equal(422, result.Error!.HttpStatus);
        await _mockTelebirrGateway.DidNotReceive().RefundFundsAsync(Arg.Any<RefundFundsRequest>());
    }

    [Fact]
    public async Task ReleaseAsync_ResolvedDispute_OrderWriteFailure_StillSettles_AndIsAudited()
    {
        // A transient write failure is not a mismatch: the money follows the verdict and a
        // later run (or an admin replay of the verdict) repairs the order.
        var orderRepo = Substitute.For<IOrderRepository>();
        orderRepo.GetByIdAsync("order-1", true).Returns(new Dictionary<string, object>
        {
            { "orderId", "order-1" }, { "status", "disputed" }, { "version", 4 }
        });
        orderRepo.UpdateAsync("order-1", Arg.Any<Dictionary<string, object>>(), Arg.Any<int>())
            .Returns(AuthResult<Dictionary<string, object>>.Failure(409, "SYNC_CONFLICT", "conflict"));
        var userRepo = Substitute.For<IUserRepository>();
        userRepo.GetUserByIdAsync(FarmerId).Returns(MakeVerifiedUser(FarmerId, "farmer"));
        var alarms = new List<string>();
        var service = new EscrowService(_mockEscrowRepo, _mockAuditRepo, _mockIdempotencyRepo, _mockTelebirrGateway,
            userRepo, orderRepo)
        { AlarmLog = alarms.Add };
        var escrow = MakeResolvedDispute("farmer_wins");
        escrow["orderId"] = "order-1";
        escrow.Remove("deliveryId");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrow);

        var result = await service.ReleaseAsync(DisputeReleaseRequest(), "system");

        Assert.True(result.IsSuccess);
        Assert.DoesNotContain(alarms, line => line.StartsWith("DISPUTE_VERDICT_ORDER_MISMATCH"));
        await _mockAuditRepo.Received(1).AppendIfAbsentAsync(Arg.Is<Dictionary<string, object>>(e =>
            e["action"].ToString() == "dispute_verdict_propagation_failed"
            && e["metadata"].ToString()!.StartsWith("legs=order:conflict;op=release;at=")));
    }

    [Theory]
    [InlineData("escrow-existing", null, "ESCROW_009")]
    [InlineData("escrow-order-order-001", "order", "ESCROW_024")]
    public async Task InitiateAsync_ResolvedButUnsettledEscrowOnTheDelivery_StillBlocks(
        string escrowId, string? source, string code)
    {
        // ESC-03: a dispute_resolved escrow still holds the money until its verdict settles.
        var existing = new Dictionary<string, object>
        {
            { "escrowId", escrowId }, { "status", "dispute_resolved" }, { "orderId", "order-001" }
        };
        if (source != null)
        {
            existing["source"] = source;
        }

        _mockEscrowRepo.GetByDeliveryIdAsync(DeliveryId).Returns(existing);

        var result = await _service.InitiateAsync(MakeInitiateRequest(), BuyerId);

        Assert.Equal(409, result.Error!.HttpStatus);
        Assert.Equal(code, result.Error.Code);
    }

    [Fact]
    public async Task InitiateAsync_OrderWithAResolvedButUnsettledEscrow_ReturnsEscrow024()
    {
        // The order-level double-charge guard (6f) counts dispute_resolved as active too.
        _mockEscrowRepo.QueryByOrderIdAsync("order-001", Arg.Any<int>()).Returns(new List<Dictionary<string, object>>
        {
            new() { { "escrowId", "escrow-order-order-001" }, { "orderId", "order-001" }, { "status", "dispute_resolved" } }
        });
        var deliveryRepo = Substitute.For<IDeliveryRepository>();
        deliveryRepo.GetByIdAsync(DeliveryId).Returns(new Dictionary<string, object>
        {
            { "deliveryId", DeliveryId }, { "buyerId", BuyerId }, { "farmerId", FarmerId },
            { "status", "pending" }, { "orderId", "order-001" }
        });
        var service = new EscrowService(_mockEscrowRepo, _mockAuditRepo, _mockIdempotencyRepo, _mockTelebirrGateway,
            _mockUserRepo, deliveryRepo: deliveryRepo);

        var result = await service.InitiateAsync(MakeInitiateRequest(), BuyerId);

        Assert.Equal("ESCROW_024", result.Error!.Code);
        await _mockTelebirrGateway.DidNotReceive().HoldFundsAsync(Arg.Any<HoldFundsRequest>());
    }

    [Fact]
    public async Task RefundAsync_ResolvedDispute_MirrorsTheOrderBeforeTheLock()
    {
        var orderRepo = Substitute.For<IOrderRepository>();
        orderRepo.GetByIdAsync("order-1", true).Returns(new Dictionary<string, object>
        {
            { "orderId", "order-1" }, { "status", "delivered" }, { "version", 2 }
        });
        orderRepo.UpdateAsync("order-1", Arg.Any<Dictionary<string, object>>(), Arg.Any<int>())
            .Returns(call => AuthResult<Dictionary<string, object>>.Success(new Dictionary<string, object>
            {
                { "orderId", "order-1" },
                { "status", ((Dictionary<string, object>)call[1])["status"] },
                { "version", (int)call[2] + 1 }
            }));
        var service = new EscrowService(_mockEscrowRepo, _mockAuditRepo, _mockIdempotencyRepo, _mockTelebirrGateway,
            _mockUserRepo, orderRepo);
        var escrow = MakeResolvedDispute("buyer_wins");
        escrow["orderId"] = "order-1";
        escrow.Remove("deliveryId");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrow);

        var result = await service.RefundAsync(DisputeRefundRequest(), "system");

        Assert.True(result.IsSuccess);
        Received.InOrder(() =>
        {
            orderRepo.UpdateAsync("order-1",
                Arg.Is<Dictionary<string, object>>(d => d["status"].ToString() == "disputed"), 2);
            orderRepo.UpdateAsync("order-1",
                Arg.Is<Dictionary<string, object>>(d => d["status"].ToString() == "dispute_resolved"), 3);
            _mockEscrowRepo.TryAcquireSettlementLockAsync("escrow-001", Arg.Any<string>(), "refund", "dispute_resolved");
        });
    }

    [Fact]
    public async Task ReleaseAsync_InvalidState_ReturnsInvalidTransition()
    {
        var escrowItem = MakeEscrowItem(status: "initiated");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        var request = new ReleaseEscrowRequest
        {
            EscrowId = "escrow-001",
            Trigger = "delivery_confirmed",
            DeliveryId = DeliveryId,
            IdempotencyKey = $"system:escrow-001:release:1708171200000"
        };

        var result = await _service.ReleaseAsync(request, "system");

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_INVALID_TRANSITION", result.Error!.Code);
        Assert.Equal(422, result.Error.HttpStatus);
    }

    [Fact]
    public async Task ReleaseAsync_NotFound_ReturnsEscrow016()
    {
        _mockEscrowRepo.GetByIdAsync("escrow-999").Returns((Dictionary<string, object>?)null);

        var request = new ReleaseEscrowRequest
        {
            EscrowId = "escrow-999",
            Trigger = "delivery_confirmed",
            DeliveryId = DeliveryId,
            IdempotencyKey = $"system:escrow-999:release:1708171200000"
        };

        var result = await _service.ReleaseAsync(request, "system");

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_016", result.Error!.Code);
        Assert.Equal(404, result.Error.HttpStatus);
    }

    [Fact]
    public async Task ReleaseAsync_DuplicateIdempotency_ReturnsCached()
    {
        var escrowItem = MakeEscrowItem(status: "completed");
        escrowItem["releasedAt"] = "2026-02-18T10:00:00Z";
        escrowItem["telebirrReleaseRef"] = "MOCK-RELEASE-REF";

        _mockIdempotencyRepo.GetAsync(Arg.Any<string>())
            .Returns(new Dictionary<string, object>
            {
                { "escrowId", "escrow-001" },
                { "status", "completed" }
            });
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        var request = new ReleaseEscrowRequest
        {
            EscrowId = "escrow-001",
            Trigger = "delivery_confirmed",
            DeliveryId = DeliveryId,
            IdempotencyKey = $"system:escrow-001:release:1708171200000"
        };

        var result = await _service.ReleaseAsync(request, "system");

        Assert.True(result.IsSuccess);
        Assert.True(result.IsDuplicate);
    }

    [Fact]
    public async Task ReleaseAsync_TelebirrFailure_ReturnsEscrow013()
    {
        var escrowItem = MakeEscrowItem(status: "escrowed");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        _mockTelebirrGateway.ReleaseFundsAsync(Arg.Any<ReleaseFundsRequest>())
            .Returns(new ReleaseFundsResponse
            {
                Success = false,
                ErrorMessage = "Release failed."
            });

        var request = new ReleaseEscrowRequest
        {
            EscrowId = "escrow-001",
            Trigger = "delivery_confirmed",
            DeliveryId = DeliveryId,
            IdempotencyKey = $"system:escrow-001:release:1708171200000"
        };

        var result = await _service.ReleaseAsync(request, "system");

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_013", result.Error!.Code);
        Assert.Equal(502, result.Error.HttpStatus);
    }

    [Fact]
    public async Task ReleaseAsync_TelebirrFailure_DeletesIdempotencyKeyNotMarkFailed()
    {
        // C-1: a transient Telebirr failure must DELETE the idempotency record,
        // not mark it "failed". A lingering record makes the retry's conditional
        // StoreAsync return false → permanent ESCROW_003 (409).
        var escrowItem = MakeEscrowItem(status: "escrowed");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        _mockTelebirrGateway.ReleaseFundsAsync(Arg.Any<ReleaseFundsRequest>())
            .Returns(new ReleaseFundsResponse { Success = false, ErrorMessage = "Release failed." });

        var request = new ReleaseEscrowRequest
        {
            EscrowId = "escrow-001",
            Trigger = "delivery_confirmed",
            DeliveryId = DeliveryId,
            IdempotencyKey = "system:escrow-001:release:1708171200000"
        };

        var result = await _service.ReleaseAsync(request, "system");

        Assert.False(result.IsSuccess);
        await _mockIdempotencyRepo.Received(1).DeleteAsync(request.IdempotencyKey);
        await _mockIdempotencyRepo.DidNotReceive().UpdateAsync(Arg.Any<string>(), "failed");
    }

    [Fact]
    public async Task ReleaseAsync_RetryAfterTransientFailure_IsNotBlocked()
    {
        var escrowItem = MakeEscrowItem(status: "escrowed");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        // Model the conditional idempotency store: it only succeeds when no
        // record is currently present. DeleteAsync clears it; had the code left
        // a "failed" record instead, the retry's StoreAsync would return false.
        var recordPresent = false;
        _mockIdempotencyRepo
            .StoreAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string?>())
            .Returns(_ =>
            {
                if (recordPresent)
                {
                    return false; // conditional write would fail
                }

                recordPresent = true;
                return true;
            });
        _mockIdempotencyRepo.When(r => r.DeleteAsync(Arg.Any<string>()))
            .Do(_ => recordPresent = false);

        // Telebirr fails on the first attempt, then succeeds on the retry.
        _mockTelebirrGateway.ReleaseFundsAsync(Arg.Any<ReleaseFundsRequest>())
            .Returns(
                new ReleaseFundsResponse { Success = false, ErrorMessage = "Transient" },
                new ReleaseFundsResponse { Success = true, TelebirrRef = "MOCK-RELEASE-REF" });

        var request = new ReleaseEscrowRequest
        {
            EscrowId = "escrow-001",
            Trigger = "delivery_confirmed",
            DeliveryId = DeliveryId,
            IdempotencyKey = "system:escrow-001:release:1708171200000"
        };

        var first = await _service.ReleaseAsync(request, "system");
        Assert.False(first.IsSuccess);
        Assert.Equal("ESCROW_013", first.Error!.Code);

        // Same idempotency key — must NOT be permanently blocked with ESCROW_003.
        var second = await _service.ReleaseAsync(request, "system");
        Assert.True(second.IsSuccess);
    }

    // ──────────────────────────────────────────────
    // DisputeAsync
    // ──────────────────────────────────────────────

    [Fact]
    public async Task DisputeAsync_SuccessAsBuyer_ReturnsDisputed()
    {
        var escrowItem = MakeEscrowItem(status: "escrowed");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        var request = new DisputeEscrowRequest
        {
            EscrowId = "escrow-001",
            DisputedBy = BuyerId,
            Reason = "damaged_goods",
            Description = "Teff bags were wet.",
            IdempotencyKey = $"{BuyerId}:escrow-001:dispute:1708171200000"
        };

        var result = await _service.DisputeAsync(request, BuyerId);

        Assert.True(result.IsSuccess);
        Assert.Equal("disputed", result.Value!.Status);
        Assert.Equal(BuyerId, result.Value.DisputedBy);
        Assert.Equal("damaged_goods", result.Value.Reason);
    }

    [Fact]
    public async Task DisputeAsync_SuccessAsFarmer_ReturnsDisputed()
    {
        var escrowItem = MakeEscrowItem(status: "escrowed");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        var request = new DisputeEscrowRequest
        {
            EscrowId = "escrow-001",
            DisputedBy = FarmerId,
            Reason = "wrong_quantity",
            IdempotencyKey = $"{FarmerId}:escrow-001:dispute:1708171200000"
        };

        var result = await _service.DisputeAsync(request, FarmerId);

        Assert.True(result.IsSuccess);
        Assert.Equal("disputed", result.Value!.Status);
    }

    // --- SIM-12: dispute propagation ---

    private static DisputeEscrowRequest MakeDisputeRequest(string disputedBy = BuyerId) => new()
    {
        EscrowId = "escrow-001",
        DisputedBy = disputedBy,
        Reason = "damaged_goods",
        Description = "Teff bags were wet.",
        IdempotencyKey = $"{disputedBy}:escrow-001:dispute:1708171200000"
    };

    private static Dictionary<string, object> MakeOrder(string orderId, string status, int version) => new()
    {
        { "orderId", orderId }, { "status", status }, { "version", version.ToString(CultureInfo.InvariantCulture) }
    };

    private static AuthResult<Dictionary<string, object>> OrderWriteOk(string orderId) =>
        AuthResult<Dictionary<string, object>>.Success(MakeOrder(orderId, "disputed", 0));

    private static AuthResult<Dictionary<string, object>> OrderWriteConflict() =>
        AuthResult<Dictionary<string, object>>.Failure(409, "SYNC_CONFLICT", "Version conflict.");

    private Task AssertPropagationFailureAudited(string expectedLeg) =>
        _mockAuditRepo.Received(1).AppendAsync(Arg.Is<Dictionary<string, object>>(e =>
            e["action"].ToString() == "dispute_propagation_failed"
            && e.ContainsKey("metadata")
            && e["metadata"].ToString()!.Contains(expectedLeg)));

    private Task AssertNoPropagationFailureAudited() =>
        _mockAuditRepo.DidNotReceive().AppendAsync(Arg.Is<Dictionary<string, object>>(e =>
            e["action"].ToString() == "dispute_propagation_failed"));

    [Fact]
    public async Task DisputeAsync_PropagatesToOrderAndDelivery()
    {
        // The fleet run: escrow disputed, but order and delivery stayed delivered and the
        // buyer could still rate the farmer.
        var escrowItem = MakeEscrowItem(status: "escrowed");
        escrowItem["orderId"] = "order-1";
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);
        var deliveryRepo = Substitute.For<IDeliveryRepository>();
        deliveryRepo.TryMarkDisputedAsync(DeliveryId, BuyerId, "damaged_goods").Returns(true);
        var orderRepo = Substitute.For<IOrderRepository>();
        orderRepo.GetByIdAsync("order-1", true).Returns(MakeOrder("order-1", "delivered", 2));
        orderRepo.UpdateAsync("order-1", Arg.Any<Dictionary<string, object>>(), 2).Returns(OrderWriteOk("order-1"));

        var result = await CreateServiceWithDeliveryAndOrderRepo(deliveryRepo, orderRepo)
            .DisputeAsync(MakeDisputeRequest(), BuyerId);

        Assert.True(result.IsSuccess);
        await deliveryRepo.Received(1).TryMarkDisputedAsync(DeliveryId, BuyerId, "damaged_goods");
        await orderRepo.Received(1).UpdateAsync("order-1",
            Arg.Is<Dictionary<string, object>>(d => d["status"].ToString() == "disputed"), 2);
        await AssertNoPropagationFailureAudited();
    }

    [Fact]
    public async Task DisputeAsync_OrderNotDelivered_IsLeftAlone()
    {
        var escrowItem = MakeEscrowItem(status: "escrowed");
        escrowItem["orderId"] = "order-1";
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);
        var deliveryRepo = Substitute.For<IDeliveryRepository>();
        var orderRepo = Substitute.For<IOrderRepository>();
        orderRepo.GetByIdAsync("order-1", true).Returns(MakeOrder("order-1", "in_transit", 2));

        var result = await CreateServiceWithDeliveryAndOrderRepo(deliveryRepo, orderRepo)
            .DisputeAsync(MakeDisputeRequest(), BuyerId);

        Assert.True(result.IsSuccess);
        await orderRepo.DidNotReceive().UpdateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>(), Arg.Any<int>());
        await AssertNoPropagationFailureAudited();
    }

    [Fact]
    public async Task DisputeAsync_ResolvesOrderFromDeliveryWhenEscrowHasNoOrderId()
    {
        // Escrows created before the order linkage carry no orderId; the delivery does.
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(MakeEscrowItem(status: "escrowed"));
        var deliveryRepo = Substitute.For<IDeliveryRepository>();
        deliveryRepo.GetByIdAsync(DeliveryId).Returns(new Dictionary<string, object>
        {
            { "deliveryId", DeliveryId }, { "orderId", "order-9" }, { "status", "delivered" }
        });
        var orderRepo = Substitute.For<IOrderRepository>();
        orderRepo.GetByIdAsync("order-9", true).Returns(MakeOrder("order-9", "delivered", 3));
        orderRepo.UpdateAsync("order-9", Arg.Any<Dictionary<string, object>>(), 3).Returns(OrderWriteOk("order-9"));

        var result = await CreateServiceWithDeliveryAndOrderRepo(deliveryRepo, orderRepo)
            .DisputeAsync(MakeDisputeRequest(), BuyerId);

        Assert.True(result.IsSuccess);
        await orderRepo.Received(1).UpdateAsync("order-9",
            Arg.Is<Dictionary<string, object>>(d => d["status"].ToString() == "disputed"), 3);
    }

    [Fact]
    public async Task DisputeAsync_PropagationFailure_DoesNotFailTheDispute()
    {
        // SIM-47: the delivery leg failing must not skip the order leg, and the failure
        // must name the leg instead of vanishing.
        var escrowItem = MakeEscrowItem(status: "escrowed");
        escrowItem["orderId"] = "order-1";
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);
        var deliveryRepo = Substitute.For<IDeliveryRepository>();
        deliveryRepo.TryMarkDisputedAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string?>())
            .ThrowsAsync(new InvalidOperationException("deliveries table unavailable"));
        var orderRepo = Substitute.For<IOrderRepository>();
        orderRepo.GetByIdAsync("order-1", true).Returns(MakeOrder("order-1", "delivered", 2));
        orderRepo.UpdateAsync("order-1", Arg.Any<Dictionary<string, object>>(), 2).Returns(OrderWriteOk("order-1"));

        var result = await CreateServiceWithDeliveryAndOrderRepo(deliveryRepo, orderRepo)
            .DisputeAsync(MakeDisputeRequest(), BuyerId);

        Assert.True(result.IsSuccess);
        Assert.Equal("disputed", result.Value!.Status);
        await orderRepo.Received(1).UpdateAsync("order-1",
            Arg.Is<Dictionary<string, object>>(d => d["status"].ToString() == "disputed"), 2);
        await AssertPropagationFailureAudited("delivery:[InvalidOperationException]");
    }

    [Fact]
    public async Task DisputeAsync_OrderWriteDenied_IsAuditedWithLeg()
    {
        // SIM-47 production failure: the escrow Lambda had read-only grants on orders, so
        // the UpdateItem was denied and the error was swallowed without a trace.
        var escrowItem = MakeEscrowItem(status: "escrowed");
        escrowItem["orderId"] = "order-1";
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);
        var deliveryRepo = Substitute.For<IDeliveryRepository>();
        deliveryRepo.TryMarkDisputedAsync(DeliveryId, BuyerId, "damaged_goods").Returns(true);
        var orderRepo = Substitute.For<IOrderRepository>();
        orderRepo.GetByIdAsync("order-1", true).Returns(MakeOrder("order-1", "delivered", 2));
        orderRepo.UpdateAsync("order-1", Arg.Any<Dictionary<string, object>>(), 2)
            .ThrowsAsync(new AmazonDynamoDBException("not authorized to perform: dynamodb:UpdateItem")
            {
                ErrorCode = "AccessDeniedException"
            });

        var result = await CreateServiceWithDeliveryAndOrderRepo(deliveryRepo, orderRepo)
            .DisputeAsync(MakeDisputeRequest(), BuyerId);

        Assert.True(result.IsSuccess);
        Assert.Equal("disputed", result.Value!.Status);
        await deliveryRepo.Received(1).TryMarkDisputedAsync(DeliveryId, BuyerId, "damaged_goods");
        await AssertPropagationFailureAudited("order:[AmazonDynamoDBException]");
    }

    [Fact]
    public async Task DisputeAsync_OrderVersionConflict_RetriesWithFreshVersion()
    {
        var escrowItem = MakeEscrowItem(status: "escrowed");
        escrowItem["orderId"] = "order-1";
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);
        var deliveryRepo = Substitute.For<IDeliveryRepository>();
        var orderRepo = Substitute.For<IOrderRepository>();
        // The first read is the pickup check (FUP-16), then the mirror reads and re-reads.
        orderRepo.GetByIdAsync("order-1", true).Returns(
            MakeOrder("order-1", "delivered", 2),
            MakeOrder("order-1", "delivered", 2),
            MakeOrder("order-1", "delivered", 3));
        orderRepo.UpdateAsync("order-1", Arg.Any<Dictionary<string, object>>(), 2).Returns(OrderWriteConflict());
        orderRepo.UpdateAsync("order-1", Arg.Any<Dictionary<string, object>>(), 3).Returns(OrderWriteOk("order-1"));

        var result = await CreateServiceWithDeliveryAndOrderRepo(deliveryRepo, orderRepo)
            .DisputeAsync(MakeDisputeRequest(), BuyerId);

        Assert.True(result.IsSuccess);
        await orderRepo.Received(1).UpdateAsync("order-1",
            Arg.Is<Dictionary<string, object>>(d => d["status"].ToString() == "disputed"), 3);
        await orderRepo.Received(2).UpdateAsync("order-1", Arg.Any<Dictionary<string, object>>(), Arg.Any<int>());
        await AssertNoPropagationFailureAudited();
    }

    [Fact]
    public async Task DisputeAsync_OrderConflictPersists_IsAuditedAfterThreeAttempts()
    {
        var escrowItem = MakeEscrowItem(status: "escrowed");
        escrowItem["orderId"] = "order-1";
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);
        var deliveryRepo = Substitute.For<IDeliveryRepository>();
        var orderRepo = Substitute.For<IOrderRepository>();
        orderRepo.GetByIdAsync("order-1", true).Returns(MakeOrder("order-1", "delivered", 2));
        orderRepo.UpdateAsync("order-1", Arg.Any<Dictionary<string, object>>(), Arg.Any<int>())
            .Returns(OrderWriteConflict());

        var result = await CreateServiceWithDeliveryAndOrderRepo(deliveryRepo, orderRepo)
            .DisputeAsync(MakeDisputeRequest(), BuyerId);

        Assert.True(result.IsSuccess);
        await orderRepo.Received(3).UpdateAsync("order-1", Arg.Any<Dictionary<string, object>>(), Arg.Any<int>());
        await AssertPropagationFailureAudited("order:conflict");
    }

    [Fact]
    public async Task DisputeAsync_OrderWriteRejected_IsAuditedWithCode()
    {
        // A non-conflict failure (order vanished between the reads) is not retried.
        var escrowItem = MakeEscrowItem(status: "escrowed");
        escrowItem["orderId"] = "order-1";
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);
        var deliveryRepo = Substitute.For<IDeliveryRepository>();
        var orderRepo = Substitute.For<IOrderRepository>();
        orderRepo.GetByIdAsync("order-1", true).Returns(MakeOrder("order-1", "delivered", 2));
        orderRepo.UpdateAsync("order-1", Arg.Any<Dictionary<string, object>>(), Arg.Any<int>())
            .Returns(AuthResult<Dictionary<string, object>>.Failure(404, "SYNC_VALIDATION", "Order not found."));

        var result = await CreateServiceWithDeliveryAndOrderRepo(deliveryRepo, orderRepo)
            .DisputeAsync(MakeDisputeRequest(), BuyerId);

        Assert.True(result.IsSuccess);
        await orderRepo.Received(1).UpdateAsync("order-1", Arg.Any<Dictionary<string, object>>(), Arg.Any<int>());
        await AssertPropagationFailureAudited("order:SYNC_VALIDATION");
    }

    [Fact]
    public async Task DisputeAsync_OrderMovedOnDuringRetry_StopsWithoutFailure()
    {
        // A concurrent writer already disputed the order: the re-read ends the leg cleanly.
        var escrowItem = MakeEscrowItem(status: "escrowed");
        escrowItem["orderId"] = "order-1";
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);
        var deliveryRepo = Substitute.For<IDeliveryRepository>();
        var orderRepo = Substitute.For<IOrderRepository>();
        // The first read is the pickup check (FUP-16), then the mirror reads and re-reads.
        orderRepo.GetByIdAsync("order-1", true).Returns(
            MakeOrder("order-1", "delivered", 2),
            MakeOrder("order-1", "delivered", 2),
            MakeOrder("order-1", "disputed", 3));
        orderRepo.UpdateAsync("order-1", Arg.Any<Dictionary<string, object>>(), 2).Returns(OrderWriteConflict());

        var result = await CreateServiceWithDeliveryAndOrderRepo(deliveryRepo, orderRepo)
            .DisputeAsync(MakeDisputeRequest(), BuyerId);

        Assert.True(result.IsSuccess);
        await orderRepo.Received(1).UpdateAsync("order-1", Arg.Any<Dictionary<string, object>>(), Arg.Any<int>());
        await AssertNoPropagationFailureAudited();
    }

    // ── FUP-16: a dispute needs the goods picked up (ESCROW_041) ──

    private (IOrderRepository Orders, IDeliveryRepository Deliveries) PickupRig(string? orderStatus, string? deliveryStatus)
    {
        var escrowItem = MakeEscrowItem(status: "escrowed");
        if (orderStatus != null)
        {
            escrowItem["orderId"] = "order-1";
        }

        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);
        var orderRepo = Substitute.For<IOrderRepository>();
        if (orderStatus != null)
        {
            orderRepo.GetByIdAsync("order-1", true).Returns(MakeOrder("order-1", orderStatus, 2));
        }

        var deliveryRepo = Substitute.For<IDeliveryRepository>();
        if (deliveryStatus != null)
        {
            deliveryRepo.GetByIdAsync(DeliveryId, true).Returns(new Dictionary<string, object>
            {
                { "deliveryId", DeliveryId }, { "status", deliveryStatus }
            });
        }

        return (orderRepo, deliveryRepo);
    }

    [Theory]
    [InlineData("funded", null)]
    [InlineData("accepted", null)]
    [InlineData("accepted", "pending")]
    [InlineData("cancelled", "cancelled")]
    [InlineData(null, "pending")]
    public async Task DisputeAsync_BeforePickup_Returns422Escrow041_AndWritesNothing(string? orderStatus, string? deliveryStatus)
    {
        var (orders, deliveries) = PickupRig(orderStatus, deliveryStatus);

        var result = await CreateServiceWithDeliveryAndOrderRepo(deliveries, orders).DisputeAsync(MakeDisputeRequest(), BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal(422, result.Error!.HttpStatus);
        Assert.Equal("ESCROW_041", result.Error.Code);
        await _mockIdempotencyRepo.DidNotReceive().StoreAsync(
            Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string?>());
        await _mockEscrowRepo.DidNotReceive().UpdateStatusAsync(
            Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string?>(), Arg.Any<Dictionary<string, object>?>());
        await deliveries.DidNotReceive().TryMarkDisputedAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string?>());
        await orders.DidNotReceive().UpdateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>(), Arg.Any<int>());
    }

    [Theory]
    [InlineData("pickup_confirmed", "pending")]
    [InlineData("in_transit", null)]
    [InlineData("accepted", "pickedUp")]
    [InlineData("accepted", "inTransit")]
    [InlineData("delivered", "delivered")]
    [InlineData(null, "pickedUp")]
    public async Task DisputeAsync_FromPickupOnward_IsAccepted(string? orderStatus, string? deliveryStatus)
    {
        var (orders, deliveries) = PickupRig(orderStatus, deliveryStatus);

        var result = await CreateServiceWithDeliveryAndOrderRepo(deliveries, orders).DisputeAsync(MakeDisputeRequest(), BuyerId);

        Assert.True(result.IsSuccess, result.Error?.Message);
        Assert.Equal("disputed", result.Value!.Status);
    }

    [Fact]
    public async Task DisputeAsync_TheOrdersActiveDeliveryDecides_NotTheEscrowsEarlierOne()
    {
        var (orders, deliveries) = PickupRig("accepted", "pending");
        var order = MakeOrder("order-1", "accepted", 2);
        order["activeDeliveryId"] = "delivery-002";
        orders.GetByIdAsync("order-1", true).Returns(order);
        deliveries.GetByIdAsync("delivery-002", true).Returns(new Dictionary<string, object>
        {
            { "deliveryId", "delivery-002" }, { "status", "inTransit" }
        });

        var result = await CreateServiceWithDeliveryAndOrderRepo(deliveries, orders).DisputeAsync(MakeDisputeRequest(), BuyerId);

        Assert.True(result.IsSuccess, result.Error?.Message);
    }

    [Fact]
    public async Task DisputeAsync_PickupReadFails_Returns503_AndWritesNothing()
    {
        var (orders, deliveries) = PickupRig("accepted", null);
        orders.GetByIdAsync("order-1", true).ThrowsAsync(new AmazonDynamoDBException("orders down"));

        var result = await CreateServiceWithDeliveryAndOrderRepo(deliveries, orders).DisputeAsync(MakeDisputeRequest(), BuyerId);

        Assert.Equal(503, result.Error!.HttpStatus);
        Assert.Equal("ESCROW_012", result.Error.Code);
        await _mockIdempotencyRepo.DidNotReceive().StoreAsync(
            Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string?>());
        await _mockEscrowRepo.DidNotReceive().UpdateStatusAsync(
            Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string?>(), Arg.Any<Dictionary<string, object>?>());
    }

    [Fact]
    public async Task DisputeAsync_ConfirmedDelivery_NeedsNoPickupRead()
    {
        var (orders, deliveries) = PickupRig("accepted", "pending");
        var escrowItem = MakeEscrowItem(status: "escrowed");
        escrowItem["orderId"] = "order-1";
        escrowItem["deliveryConfirmedAt"] = DateTime.UtcNow.AddHours(-1).ToString("o");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        var result = await CreateServiceWithDeliveryAndOrderRepo(deliveries, orders).DisputeAsync(MakeDisputeRequest(), BuyerId);

        Assert.True(result.IsSuccess, result.Error?.Message);
    }

    [Fact]
    public async Task DisputeAsync_NothingToJudgeBy_IsAllowedAsBefore()
    {
        // No order on the escrow and no delivery row: no evidence the goods are still at the farm.
        var (orders, deliveries) = PickupRig(null, null);

        var result = await CreateServiceWithDeliveryAndOrderRepo(deliveries, orders).DisputeAsync(MakeDisputeRequest(), BuyerId);

        Assert.True(result.IsSuccess, result.Error?.Message);
    }

    // ── Persona simulation BUG-8: "not delivered" while the goods are on the road ──

    private static DisputeEscrowRequest NotDeliveredRequest(string disputedBy = BuyerId) => new()
    {
        EscrowId = "escrow-001",
        DisputedBy = disputedBy,
        Reason = "not_delivered",
        IdempotencyKey = $"{disputedBy}:escrow-001:dispute:1708171200000"
    };

    /// <summary>An order behind the escrow whose delivery is on the road, picked up <paramref name="pickedUpHoursAgo"/> hours ago.</summary>
    private (IOrderRepository Orders, IDeliveryRepository Deliveries) OnTheRoadRig(
        string deliveryStatus, double pickedUpHoursAgo, DateTime? dropoffDeadlineAt = null)
    {
        var (orders, deliveries) = PickupRig("pickup_confirmed", deliveryStatus);
        var order = MakeOrder("order-1", "pickup_confirmed", 2);
        if (dropoffDeadlineAt is { } deadline)
        {
            order["dropoffDeadlineAt"] = deadline.ToString("o");
        }

        orders.GetByIdAsync("order-1", true).Returns(order);
        deliveries.GetByIdAsync(DeliveryId, true).Returns(new Dictionary<string, object>
        {
            { "deliveryId", DeliveryId }, { "status", deliveryStatus },
            { "pickedUpAt", DateTime.UtcNow.AddHours(-pickedUpHoursAgo).ToString("o") }
        });
        return (orders, deliveries);
    }

    private async Task AssertNothingFrozen()
    {
        await _mockIdempotencyRepo.DidNotReceive().StoreAsync(
            Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string?>());
        await _mockEscrowRepo.DidNotReceive().UpdateStatusAsync(
            Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string?>(), Arg.Any<Dictionary<string, object>?>());
        await _mockEscrowRepo.DidNotReceive().TryUpdateStatusWithAsync(
            Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(),
            Arg.Any<Dictionary<string, object>?>(), Arg.Any<IReadOnlyList<TransactWriteItem>>());
    }

    [Theory]
    [InlineData("pickedUp")]
    [InlineData("inTransit")]
    public async Task DisputeAsync_BuyerSaysNotDelivered_WhileTheTruckDrives_IsRefused_AndNothingIsFrozen(string deliveryStatus)
    {
        // BUG-8: 30 seconds after the pickup the buyer froze the money as "not delivered".
        var (orders, deliveries) = OnTheRoadRig(deliveryStatus, pickedUpHoursAgo: 0.01);

        var result = await CreateServiceWithDeliveryAndOrderRepo(deliveries, orders).DisputeAsync(NotDeliveredRequest(), BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal(422, result.Error!.HttpStatus);
        // The code every released app already explains; apps since FUP-180 key on the reason, older
        // ones on the start of the text.
        Assert.Equal("ESCROW_INVALID_TRANSITION", result.Error.Code);
        Assert.Equal("goods_on_the_way", result.Error.Reason);
        Assert.StartsWith("The goods are still on the way. You can report them as not delivered after ", result.Error.Message);
        Assert.EndsWith(" UTC. For any other problem, choose another reason.", result.Error.Message);
        await AssertNothingFrozen();
    }

    [Fact]
    public async Task DisputeAsync_NotDeliveredOnTheRoad_NamesTheOrdersStampedDeadline()
    {
        // With dropoffClassification on the order carries T8; that is the time the buyer is told.
        var deadline = DateTime.UtcNow.AddHours(30);
        var (orders, deliveries) = OnTheRoadRig("inTransit", pickedUpHoursAgo: 100, dropoffDeadlineAt: deadline);

        var result = await CreateServiceWithDeliveryAndOrderRepo(deliveries, orders).DisputeAsync(NotDeliveredRequest(), BuyerId);

        Assert.Equal("ESCROW_INVALID_TRANSITION", result.Error!.Code);
        Assert.Contains(deadline.ToString("yyyy-MM-dd HH:mm", CultureInfo.InvariantCulture) + " UTC", result.Error.Message);
    }

    [Theory]
    [InlineData("damaged_goods")]
    [InlineData("wrong_quantity")]
    [InlineData("wrong_crop")]
    [InlineData("quality_mismatch")]
    [InlineData("other")]
    public async Task DisputeAsync_AnyOtherReason_WhileTheTruckDrives_IsAcceptedAsBefore(string reason)
    {
        var (orders, deliveries) = OnTheRoadRig("inTransit", pickedUpHoursAgo: 0.01);

        var result = await CreateServiceWithDeliveryAndOrderRepo(deliveries, orders)
            .DisputeAsync(NotDeliveredRequest() with { Reason = reason }, BuyerId);

        Assert.True(result.IsSuccess, result.Error?.Message);
        Assert.Equal("disputed", result.Value!.Status);
    }

    [Fact]
    public async Task DisputeAsync_TheFarmersNotDelivered_WhileTheTruckDrives_IsAcceptedAsBefore()
    {
        // The rule holds back the buyer only: the farmer's disputes stay as they are.
        var (orders, deliveries) = OnTheRoadRig("inTransit", pickedUpHoursAgo: 0.01);

        var result = await CreateServiceWithDeliveryAndOrderRepo(deliveries, orders)
            .DisputeAsync(NotDeliveredRequest(FarmerId), FarmerId);

        Assert.True(result.IsSuccess, result.Error?.Message);
    }

    [Fact]
    public async Task DisputeAsync_NotDelivered_AfterTheDeliveryDeadline_IsAccepted()
    {
        // T8 as the contract computes it: 72 hours after the pickup. One hour later the truck is overdue.
        var (orders, deliveries) = OnTheRoadRig("inTransit", pickedUpHoursAgo: 73);

        var result = await CreateServiceWithDeliveryAndOrderRepo(deliveries, orders).DisputeAsync(NotDeliveredRequest(), BuyerId);

        Assert.True(result.IsSuccess, result.Error?.Message);
        Assert.Equal("disputed", result.Value!.Status);
    }

    [Fact]
    public async Task DisputeAsync_NotDelivered_AfterTheOrdersStampedDeadline_IsAccepted()
    {
        var (orders, deliveries) = OnTheRoadRig("inTransit", pickedUpHoursAgo: 2, dropoffDeadlineAt: DateTime.UtcNow.AddMinutes(-5));

        var result = await CreateServiceWithDeliveryAndOrderRepo(deliveries, orders).DisputeAsync(NotDeliveredRequest(), BuyerId);

        Assert.True(result.IsSuccess, result.Error?.Message);
    }

    [Fact]
    public async Task DisputeAsync_NotDelivered_AfterAConfirmedDelivery_IsAcceptedAsBefore()
    {
        // BUG-6 stays a dispute (the evidence is stamped for the admin); only goods on the road are held back.
        var (orders, deliveries) = OnTheRoadRig("inTransit", pickedUpHoursAgo: 0.01);
        var escrowItem = MakeEscrowItem(status: "escrowed");
        escrowItem["orderId"] = "order-1";
        escrowItem["deliveryConfirmedAt"] = DateTime.UtcNow.AddMinutes(-1).ToString("o");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        var result = await CreateServiceWithDeliveryAndOrderRepo(deliveries, orders).DisputeAsync(NotDeliveredRequest(), BuyerId);

        Assert.True(result.IsSuccess, result.Error?.Message);
    }

    [Fact]
    public async Task DisputeAsync_NotDelivered_OnADeliveryWithoutAPickupTime_IsNotHeldBack()
    {
        // Nothing to compute a deadline from: an honest buyer is never refused on a guess.
        var (orders, deliveries) = PickupRig("pickup_confirmed", "pickedUp");

        var result = await CreateServiceWithDeliveryAndOrderRepo(deliveries, orders).DisputeAsync(NotDeliveredRequest(), BuyerId);

        Assert.True(result.IsSuccess, result.Error?.Message);
    }

    [Fact]
    public void NotDeliveredOpensAt_OnlyWhileOnTheRoad_TheOrdersDeadlineFirst()
    {
        var pickedUpAt = new DateTime(2026, 11, 19, 8, 46, 0, DateTimeKind.Utc);
        Dictionary<string, object> Delivery(string status) => new()
        {
            { "deliveryId", DeliveryId }, { "status", status }, { "pickedUpAt", pickedUpAt.ToString("o") }
        };
        var stamped = new Dictionary<string, object> { { "dropoffDeadlineAt", "2026-11-25T00:00:00.0000000Z" } };

        Assert.Equal(pickedUpAt.AddHours(72), EscrowService.NotDeliveredOpensAt(null, Delivery("pickedUp"), TimeSpan.FromHours(72)));
        Assert.Equal(pickedUpAt.AddHours(48), EscrowService.NotDeliveredOpensAt(MakeOrder("order-1", "in_transit", 2), Delivery("inTransit"), TimeSpan.FromHours(48)));
        Assert.Equal(new DateTime(2026, 11, 25, 0, 0, 0, DateTimeKind.Utc),
            EscrowService.NotDeliveredOpensAt(stamped, Delivery("inTransit"), TimeSpan.FromHours(72)));
        Assert.Null(EscrowService.NotDeliveredOpensAt(stamped, Delivery("delivered"), TimeSpan.FromHours(72)));
        Assert.Null(EscrowService.NotDeliveredOpensAt(stamped, Delivery("pending"), TimeSpan.FromHours(72)));
        Assert.Null(EscrowService.NotDeliveredOpensAt(stamped, null, TimeSpan.FromHours(72)));
    }

    // ── Persona simulation BUG-6: the handoff evidence stamped on a new dispute ──

    private static Dictionary<string, object> AuditRow(string action, string actor, string timestamp, string? metadata = null)
    {
        var row = new Dictionary<string, object>
        {
            { "entityType", "delivery" }, { "entityId", DeliveryId }, { "action", action },
            { "actor", actor }, { "timestamp", timestamp }
        };
        if (metadata != null)
        {
            row["metadata"] = metadata;
        }

        return row;
    }

    /// <summary>A delivery the buyer confirmed by QR with a fix, picked up by code without one, and its audit rows.</summary>
    private EscrowService ConfirmedHandoffRig(string confirmedBy = BuyerId)
    {
        var escrowItem = MakeEscrowItem(status: "escrowed");
        escrowItem["deliveryConfirmedAt"] = DateTime.UtcNow.AddMinutes(-1).ToString("o");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);
        var deliveries = Substitute.For<IDeliveryRepository>();
        deliveries.GetByIdAsync(DeliveryId, true).Returns(new Dictionary<string, object>
        {
            { "deliveryId", DeliveryId }, { "status", "delivered" }, { "truckerId", "trucker-1" }, { "buyerId", BuyerId },
            { "pickedUpAt", "2026-11-19T08:46:00.0000000Z" }, { "confirmedAt", "2026-11-19T08:47:45.0000000Z" },
            { "gpsDropoff", new Dictionary<string, object> { { "latitude", "9.6" }, { "longitude", "39.5" } } }
        });
        var txAudit = Substitute.For<ITransactionAuditRepository>();
        txAudit.GetByEntityAsync(DeliveryId).Returns(new List<Dictionary<string, object>>
        {
            AuditRow("picked_up", "trucker-1", "2026-11-19T08:46:00.0000000Z", "handoff=code"),
            AuditRow("delivered", confirmedBy, "2026-11-19T08:47:45.0000000Z", "handoff=qr")
        });
        Dictionary<string, object>? captured = null;
        _mockEscrowRepo.UpdateStatusAsync("escrow-001", Arg.Any<string>(), "disputed", "escrowed",
                Arg.Do<Dictionary<string, object>?>(f => captured = f))
            .Returns(Task.CompletedTask);
        _capturedDisputeFields = () => captured;
        return new EscrowService(_mockEscrowRepo, _mockAuditRepo, _mockIdempotencyRepo, _mockTelebirrGateway,
            _mockUserRepo, null, deliveries, null, txAudit);
    }

    private Func<Dictionary<string, object>?> _capturedDisputeFields = () => null;

    [Fact]
    public async Task DisputeAsync_StampsTheHandoffEvidence_AndThatTheDisputerConfirmedReceipt()
    {
        // BUG-6: the buyer confirmed the handoff by QR and GPS, then said "not delivered".
        var service = ConfirmedHandoffRig();

        var result = await service.DisputeAsync(NotDeliveredRequest(), BuyerId);

        Assert.True(result.IsSuccess, result.Error?.Message);
        var evidence = Assert.IsType<Dictionary<string, object>>(_capturedDisputeFields()![DisputeHandoffEvidence.Field]);
        Assert.Equal(DeliveryId, evidence["deliveryId"]);
        Assert.Equal("delivered", evidence["deliveryStatus"]);
        Assert.Equal(false, evidence["selfPickup"]);
        Assert.Equal("2026-11-19T08:46:00.0000000Z", evidence["pickedUpAt"]);
        Assert.Equal("code", evidence["pickupMethod"]);
        Assert.Equal("trucker-1", evidence["pickupBy"]);
        Assert.Equal(false, evidence["pickupFix"]); // BUG-5: no fix at the pickup
        Assert.Equal("2026-11-19T08:47:45.0000000Z", evidence["confirmedAt"]);
        Assert.Equal("qr", evidence["confirmMethod"]);
        Assert.Equal(BuyerId, evidence["confirmedBy"]);
        Assert.Equal(true, evidence["dropoffFix"]);
        Assert.Equal(true, evidence["confirmedByDisputer"]);
    }

    [Fact]
    public async Task DisputeAsync_TheFarmersDispute_OfADeliveryTheBuyerConfirmed_IsNotMarkedConfirmedByDisputer()
    {
        var service = ConfirmedHandoffRig();

        var result = await service.DisputeAsync(MakeDisputeRequest(FarmerId), FarmerId);

        Assert.True(result.IsSuccess, result.Error?.Message);
        var evidence = Assert.IsType<Dictionary<string, object>>(_capturedDisputeFields()![DisputeHandoffEvidence.Field]);
        Assert.Equal(false, evidence["confirmedByDisputer"]);
    }

    [Fact]
    public async Task DisputeAsync_EvidenceThatCannotBeRead_NeverFailsTheDispute()
    {
        var escrowItem = MakeEscrowItem(status: "escrowed");
        escrowItem["deliveryConfirmedAt"] = DateTime.UtcNow.AddMinutes(-1).ToString("o");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);
        var deliveries = Substitute.For<IDeliveryRepository>();
        deliveries.GetByIdAsync(DeliveryId, true).ThrowsAsync(new AmazonDynamoDBException("deliveries down"));
        Dictionary<string, object>? captured = null;
        _mockEscrowRepo.UpdateStatusAsync("escrow-001", Arg.Any<string>(), "disputed", "escrowed",
                Arg.Do<Dictionary<string, object>?>(f => captured = f))
            .Returns(Task.CompletedTask);

        var result = await CreateServiceWithDeliveryRepo(deliveries).DisputeAsync(MakeDisputeRequest(), BuyerId);

        Assert.True(result.IsSuccess, result.Error?.Message);
        Assert.False(captured!.ContainsKey(DisputeHandoffEvidence.Field));
    }

    [Fact]
    public void HandoffEvidence_WithoutAnAuditRow_LeavesOutWhoAndHow_AndNeverGuessesTheFlag()
    {
        var delivery = new Dictionary<string, object>
        {
            { "deliveryId", DeliveryId }, { "status", "delivered" }, { "deliveryType", "self_pickup" },
            { "confirmedAt", "2026-11-19T08:47:45.0000000Z" },
            { "gpsDropoff", new Dictionary<string, object> { { "latitude", "0" }, { "longitude", "0" } } }
        };

        var evidence = DisputeHandoffEvidence.Build(delivery, new List<Dictionary<string, object>>(), BuyerId)!;

        Assert.Equal(true, evidence["selfPickup"]);
        Assert.False(evidence.ContainsKey("pickedUpAt"));
        Assert.False(evidence.ContainsKey("confirmedBy"));
        Assert.False(evidence.ContainsKey("confirmMethod"));
        Assert.False(evidence.ContainsKey("confirmedByDisputer"));
        Assert.Equal(false, evidence["dropoffFix"]); // (0, 0) is no fix
        Assert.Null(DisputeHandoffEvidence.Build(null, new List<Dictionary<string, object>>(), BuyerId));
    }

    [Fact]
    public void HandoffEvidence_TakesTheMethodStampedOnTheDelivery_ElseTheAuditRows()
    {
        // GCR-01: the delivery's own pickupMethod and dropoffMethod win; a delivery from before them keeps the
        // audit row's, and a stamp that is not qr or code is no method.
        var delivery = new Dictionary<string, object>
        {
            { "deliveryId", DeliveryId }, { "status", "delivered" },
            { "pickedUpAt", "2026-11-19T06:00:00.0000000Z" }, { "pickupMethod", "code" },
            { "confirmedAt", "2026-11-19T08:47:45.0000000Z" }, { "dropoffMethod", "typed" }
        };
        var audit = new List<Dictionary<string, object>>
        {
            new() { { "entityType", "delivery" }, { "entityId", DeliveryId }, { "action", "picked_up" },
                { "actor", "trucker-1" }, { "metadata", "handoff=qr" }, { "timestamp", "2026-11-19T06:00:01Z" } },
            new() { { "entityType", "delivery" }, { "entityId", DeliveryId }, { "action", "delivered" },
                { "actor", BuyerId }, { "metadata", "handoff=qr" }, { "timestamp", "2026-11-19T08:47:46Z" } }
        };

        var evidence = DisputeHandoffEvidence.Build(delivery, audit, BuyerId)!;

        Assert.Equal("code", evidence["pickupMethod"]);
        Assert.Equal("qr", evidence["confirmMethod"]);
        delivery.Remove("pickupMethod");
        delivery["dropoffMethod"] = "code";
        evidence = DisputeHandoffEvidence.Build(delivery, audit, BuyerId)!;
        Assert.Equal("qr", evidence["pickupMethod"]);
        Assert.Equal("code", evidence["confirmMethod"]);
    }

    [Fact]
    public void HandoffEvidence_IsNeverOnAPartysEscrowRead()
    {
        // The party mapper builds the dispute without it, whatever the row holds.
        var escrowItem = MakeEscrowItem(status: "disputed");
        escrowItem["disputeId"] = "dispute-1";
        escrowItem["disputedBy"] = BuyerId;
        escrowItem["disputeReason"] = "not_delivered";
        escrowItem["disputeCreatedAt"] = "2026-11-19T08:48:18.0000000Z";
        escrowItem[DisputeHandoffEvidence.Field] = new Dictionary<string, object>
        {
            { "deliveryId", DeliveryId }, { "confirmedByDisputer", true }
        };

        var dto = EscrowService.MapToEscrowDto(escrowItem);

        Assert.NotNull(dto.Dispute);
        Assert.Null(dto.Dispute!.HandoffEvidence);
        var json = JsonSerializer.Serialize(dto, AppJsonContext.Default.EscrowDto);
        Assert.DoesNotContain("confirmedByDisputer", json);
        Assert.DoesNotContain("handoffEvidence", json, StringComparison.OrdinalIgnoreCase);
    }

    // ── FUP-53: the order the pickup rule judged is checked again inside the freeze's transaction ──

    private const string OrderCreatedAt = "2026-10-01T09:00:00.0000000Z";
    private static readonly TransactWriteItem NotClosedCheck = new() { ConditionCheck = new ConditionCheck { ConditionExpression = "not closed" } };

    /// <summary>A picked-up order with its sort key, so the freeze carries the order check.</summary>
    private (IOrderRepository Orders, IDeliveryRepository Deliveries) OrderCheckRig(EscrowLinkedWriteOutcome outcome)
    {
        var (orders, deliveries) = PickupRig("in_transit", null);
        var order = MakeOrder("order-1", "in_transit", 2);
        order["createdAt"] = OrderCreatedAt;
        orders.GetByIdAsync("order-1", true).Returns(order);
        orders.BuildNotClosedCheck("order-1", OrderCreatedAt).Returns(NotClosedCheck);
        _mockEscrowRepo.TryUpdateStatusWithAsync("escrow-001", Arg.Any<string>(), "disputed", "escrowed",
            Arg.Any<Dictionary<string, object>?>(), Arg.Any<IReadOnlyList<TransactWriteItem>>()).Returns(outcome);
        return (orders, deliveries);
    }

    private Task FreezeCarriedTheOrderCheck() => _mockEscrowRepo.Received(1).TryUpdateStatusWithAsync(
        "escrow-001", Arg.Any<string>(), "disputed", "escrowed",
        Arg.Is<Dictionary<string, object>?>(f => f != null && f.ContainsKey("disputeId")),
        Arg.Is<IReadOnlyList<TransactWriteItem>>(l => l.Count == 1 && l[0] == NotClosedCheck));

    [Fact]
    public async Task DisputeAsync_OrderBehindTheEscrow_FreezesInOneTransactionWithTheOrderCheck()
    {
        var (orders, deliveries) = OrderCheckRig(EscrowLinkedWriteOutcome.Written);

        var result = await CreateServiceWithDeliveryAndOrderRepo(deliveries, orders).DisputeAsync(MakeDisputeRequest(), BuyerId);

        Assert.True(result.IsSuccess, result.Error?.Message);
        Assert.Equal("disputed", result.Value!.Status);
        await FreezeCarriedTheOrderCheck();
        await _mockEscrowRepo.DidNotReceive().UpdateStatusAsync(
            "escrow-001", Arg.Any<string>(), "disputed", Arg.Any<string?>(), Arg.Any<Dictionary<string, object>?>());
        await _mockIdempotencyRepo.Received(1).UpdateAsync(Arg.Any<string>(), "completed");
    }

    [Fact]
    public async Task DisputeAsync_OrderClosedSinceItWasRead_GetsTheScheduledRefundAnswer_KeyFreed_NothingFrozen()
    {
        var (orders, deliveries) = OrderCheckRig(EscrowLinkedWriteOutcome.LinkedItemRefused);
        var unchanged = MakeEscrowItem(status: "escrowed");
        unchanged["orderId"] = "order-1";
        _mockEscrowRepo.GetByIdAsync("escrow-001", true).Returns(unchanged);
        var request = MakeDisputeRequest();

        var result = await CreateServiceWithDeliveryAndOrderRepo(deliveries, orders).DisputeAsync(request, BuyerId);

        Assert.Equal(409, result.Error!.HttpStatus);
        Assert.Equal("ESCROW_INVALID_TRANSITION", result.Error.Code);
        // The existing answer, word for word: apps before FUP-180 read "refund to the buyer is scheduled"
        // (FUP-77); later ones the reason.
        Assert.Equal("A refund to the buyer is scheduled for this escrow; it can no longer be disputed.", result.Error.Message);
        Assert.Equal("refund_scheduled", result.Error.Reason);
        await FreezeCarriedTheOrderCheck();
        await _mockIdempotencyRepo.Received(1).DeleteAsync(request.IdempotencyKey);
        await _mockIdempotencyRepo.DidNotReceive().UpdateAsync(Arg.Any<string>(), Arg.Any<string>());
        await _mockAuditRepo.DidNotReceive().AppendAsync(Arg.Is<Dictionary<string, object>>(a => a["action"].ToString() == "dispute"));
        await orders.DidNotReceive().UpdateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>(), Arg.Any<int>());
    }

    [Fact]
    public async Task DisputeAsync_OrderClosedAndEscrowMovedOn_KeepsTheLostRaceAnswer()
    {
        // Another dispute won the escrow too: the answer is the one a lost race gives (ESCROW_020).
        var (orders, deliveries) = OrderCheckRig(EscrowLinkedWriteOutcome.LinkedItemRefused);
        _mockEscrowRepo.GetByIdAsync("escrow-001", true).Returns(MakeEscrowItem(status: "disputed"));

        var result = await CreateServiceWithDeliveryAndOrderRepo(deliveries, orders).DisputeAsync(MakeDisputeRequest(), BuyerId);

        Assert.Equal(409, result.Error!.HttpStatus);
        Assert.Equal("ESCROW_020", result.Error.Code);
    }

    [Fact]
    public async Task DisputeAsync_EscrowsOwnConditionFailedInTheTransaction_IsTheLostRaceAnswer_AsBefore()
    {
        var (orders, deliveries) = OrderCheckRig(EscrowLinkedWriteOutcome.EscrowRefused);
        var locked = MakeEscrowItem(status: "escrowed");
        locked["settlementLock"] = "release";
        _mockEscrowRepo.GetByIdAsync("escrow-001", true).Returns(locked);
        var request = MakeDisputeRequest();

        var result = await CreateServiceWithDeliveryAndOrderRepo(deliveries, orders).DisputeAsync(request, BuyerId);

        Assert.Equal(409, result.Error!.HttpStatus);
        Assert.Equal("A settlement is in progress for this escrow; it can no longer be disputed.", result.Error.Message);
        await _mockIdempotencyRepo.Received(1).DeleteAsync(request.IdempotencyKey);
    }

    [Fact]
    public async Task DisputeAsync_FreezeTransactionMeetsAnotherTransaction_IsAnsweredFromTheEscrow_NeverA500()
    {
        var (orders, deliveries) = OrderCheckRig(EscrowLinkedWriteOutcome.Written);
        _mockEscrowRepo.TryUpdateStatusWithAsync("escrow-001", Arg.Any<string>(), "disputed", "escrowed",
                Arg.Any<Dictionary<string, object>?>(), Arg.Any<IReadOnlyList<TransactWriteItem>>())
            .ThrowsAsync(new TransactionCanceledException("conflict")
            {
                CancellationReasons = new List<CancellationReason> { new() { Code = "TransactionConflict" }, new() { Code = "None" } }
            });
        var armed = MakeEscrowItem(status: "escrowed");
        armed["refundReason"] = "order_cancelled";
        _mockEscrowRepo.GetByIdAsync("escrow-001", true).Returns(armed);
        var request = MakeDisputeRequest();

        var result = await CreateServiceWithDeliveryAndOrderRepo(deliveries, orders).DisputeAsync(request, BuyerId);

        Assert.Equal(409, result.Error!.HttpStatus);
        Assert.Contains("refund to the buyer is scheduled", result.Error.Message);
        Assert.Equal("refund_scheduled", result.Error.Reason);
        await _mockIdempotencyRepo.Received(1).DeleteAsync(request.IdempotencyKey);
    }

    [Fact]
    public async Task DisputeAsync_PropagationAuditWriteFails_StillSucceeds()
    {
        // Losing the failure row must not turn a recorded dispute into a 500.
        var escrowItem = MakeEscrowItem(status: "escrowed");
        escrowItem["orderId"] = "order-1";
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);
        var deliveryRepo = Substitute.For<IDeliveryRepository>();
        var orderRepo = Substitute.For<IOrderRepository>();
        orderRepo.GetByIdAsync("order-1", true).Returns(MakeOrder("order-1", "delivered", 2));
        orderRepo.UpdateAsync("order-1", Arg.Any<Dictionary<string, object>>(), Arg.Any<int>())
            .ThrowsAsync(new AmazonDynamoDBException("denied"));
        _mockAuditRepo.AppendAsync(Arg.Is<Dictionary<string, object>>(e =>
                e["action"].ToString() == "dispute_propagation_failed"))
            .ThrowsAsync(new AmazonDynamoDBException("audit table unavailable"));

        var result = await CreateServiceWithDeliveryAndOrderRepo(deliveryRepo, orderRepo)
            .DisputeAsync(MakeDisputeRequest(), BuyerId);

        Assert.True(result.IsSuccess);
        Assert.Equal("disputed", result.Value!.Status);
        await _mockIdempotencyRepo.Received(1).UpdateAsync(MakeDisputeRequest().IdempotencyKey, "completed");
    }

    // ──────────────────────────────────────────────
    // ESC-07: the freeze a delivery dispute needs first
    // ──────────────────────────────────────────────

    private static Dictionary<string, object> MakeOrderEscrow(string status, string? deliveryId = DeliveryId)
    {
        var escrow = MakeEscrowItem(escrowId: "escrow-order-order-1", status: status);
        escrow["orderId"] = "order-1";
        if (deliveryId == null)
        {
            escrow.Remove("deliveryId");
        }
        else
        {
            escrow["deliveryId"] = deliveryId;
        }

        return escrow;
    }

    [Fact]
    public async Task FreezeForDeliveryDispute_StampsTheSameHandoffEvidence()
    {
        // BUG-6 through sync: the buyer confirmed, then disputed the delivery from the app.
        _mockEscrowRepo.GetByIdAsync("escrow-order-order-1", true).Returns(MakeOrderEscrow("escrowed"));
        var deliveries = Substitute.For<IDeliveryRepository>();
        deliveries.GetByIdAsync(DeliveryId, true).Returns(new Dictionary<string, object>
        {
            { "deliveryId", DeliveryId }, { "status", "delivered" }, { "deliveryType", "self_pickup" },
            { "confirmedAt", "2026-11-19T08:47:38.0000000Z" },
            { "gpsDropoff", new Dictionary<string, object> { { "latitude", "9.68" }, { "longitude", "39.53" } } }
        });
        var txAudit = Substitute.For<ITransactionAuditRepository>();
        txAudit.GetByEntityAsync(DeliveryId).Returns(new List<Dictionary<string, object>>
        {
            AuditRow("delivered", BuyerId, "2026-11-19T08:47:38.0000000Z", "handoff=code")
        });
        var service = new EscrowService(_mockEscrowRepo, _mockAuditRepo, _mockIdempotencyRepo, _mockTelebirrGateway,
            _mockUserRepo, null, deliveries, null, txAudit);

        var frozen = await service.FreezeForDeliveryDisputeAsync(DeliveryId, "order-1", BuyerId, "never arrived");

        Assert.Equal(DeliveryDisputeFreeze.Frozen, frozen.Outcome);
        await _mockEscrowRepo.Received(1).UpdateStatusAsync(
            "escrow-order-order-1", Arg.Any<string>(), "disputed", "escrowed",
            Arg.Is<Dictionary<string, object>>(f =>
                f.ContainsKey(DisputeHandoffEvidence.Field)
                && (bool)((Dictionary<string, object>)f[DisputeHandoffEvidence.Field])["selfPickup"]
                && (bool)((Dictionary<string, object>)f[DisputeHandoffEvidence.Field])["dropoffFix"]
                && (string)((Dictionary<string, object>)f[DisputeHandoffEvidence.Field])["confirmMethod"] == "code"
                && (bool)((Dictionary<string, object>)f[DisputeHandoffEvidence.Field])["confirmedByDisputer"]));
    }

    [Fact]
    public async Task FreezeForDeliveryDispute_FreezesTheOrderEscrow_FromAConsistentRead()
    {
        // A delivery disputed through sync must freeze the escrow, or the 48-hour
        // auto-release would still pay the farmer.
        _mockEscrowRepo.GetByIdAsync("escrow-order-order-1", true).Returns(MakeOrderEscrow("escrowed"));

        var frozen = await _service.FreezeForDeliveryDisputeAsync(DeliveryId, "order-1", BuyerId, "wet bags");

        Assert.Equal(DeliveryDisputeFreeze.Frozen, frozen.Outcome);
        Assert.True(frozen.MayMirror);
        Assert.Equal("escrow-order-order-1", frozen.EscrowId);
        await _mockEscrowRepo.Received(1).UpdateStatusAsync(
            "escrow-order-order-1", "2026-02-17T10:00:00.0000000Z", "disputed", "escrowed",
            Arg.Is<Dictionary<string, object>>(f =>
                f["disputeReason"].ToString() == "other"
                && f["disputeDescription"].ToString() == "wet bags"
                && f["disputedBy"].ToString() == BuyerId));
        await _mockEscrowRepo.DidNotReceive().GetByDeliveryIdAsync(Arg.Any<string>());
        await _mockAuditRepo.Received(1).AppendIfAbsentAsync(Arg.Is<Dictionary<string, object>>(e =>
            e["action"].ToString() == "dispute" && e["toState"].ToString() == "disputed"));
    }

    [Theory]
    [InlineData("released")]
    [InlineData("completed")]
    [InlineData("refunded")]
    [InlineData("dispute_resolved")]
    [InlineData("initiated")]
    [InlineData("cancelled")]
    [InlineData("held")]
    [InlineData("something_new")]
    public async Task FreezeForDeliveryDispute_EscrowHoldingNoMoney_IsRefused(string status)
    {
        // ESC-07: every status but escrowed and disputed fails closed.
        _mockEscrowRepo.GetByIdAsync("escrow-order-order-1", true).Returns(MakeOrderEscrow(status));

        var frozen = await _service.FreezeForDeliveryDisputeAsync(DeliveryId, "order-1", BuyerId, null);

        Assert.Equal(DeliveryDisputeFreeze.RefusedNotHeld, frozen.Outcome);
        Assert.Equal(status, frozen.EscrowStatus);
        Assert.False(frozen.MayMirror);
        await _mockEscrowRepo.DidNotReceive().UpdateStatusAsync(
            Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string?>(), Arg.Any<Dictionary<string, object>?>());
        await _mockAuditRepo.Received(1).AppendAsync(Arg.Is<Dictionary<string, object>>(e =>
            e["action"].ToString() == "dispute_refused_not_held"
            && e["metadata"].ToString() == $"deliveryId={DeliveryId}"));
    }

    [Fact]
    public async Task FreezeForDeliveryDispute_UnlinkedRefundedOrderEscrow_IsRefusedNotMissing()
    {
        // The order escrow is read with no status filter: a refunded one never on the
        // DeliveryIndex is "holds no money", not "no escrow".
        _mockEscrowRepo.GetByIdAsync("escrow-order-order-1", true).Returns(MakeOrderEscrow("refunded", deliveryId: null));

        var frozen = await _service.FreezeForDeliveryDisputeAsync(DeliveryId, "order-1", BuyerId, null);

        Assert.Equal(DeliveryDisputeFreeze.RefusedNotHeld, frozen.Outcome);
    }

    [Fact]
    public async Task FreezeForDeliveryDispute_AlreadyDisputed_WritesNothing_AndMayMirror()
    {
        _mockEscrowRepo.GetByIdAsync("escrow-order-order-1", true).Returns(MakeOrderEscrow("disputed"));

        var frozen = await _service.FreezeForDeliveryDisputeAsync(DeliveryId, "order-1", BuyerId, null);

        Assert.Equal(DeliveryDisputeFreeze.AlreadyDisputed, frozen.Outcome);
        Assert.True(frozen.MayMirror);
        await _mockEscrowRepo.DidNotReceive().UpdateStatusAsync(
            Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string?>(), Arg.Any<Dictionary<string, object>?>());
        await _mockAuditRepo.DidNotReceive().AppendAsync(Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task FreezeForDeliveryDispute_AlreadyDisputed_EnsuresItsDisputeRow()
    {
        var escrow = MakeOrderEscrow("disputed");
        escrow["disputeCreatedAt"] = "2026-10-09T08:00:00.0000000Z";
        escrow["disputeAuditAt"] = "2026-10-09T08:00:00.0000000Z";
        escrow["disputedBy"] = FarmerId;
        _mockEscrowRepo.GetByIdAsync("escrow-order-order-1", true).Returns(escrow);

        await _service.FreezeForDeliveryDisputeAsync(DeliveryId, "order-1", BuyerId, null);

        await _mockAuditRepo.Received(1).AppendIfAbsentAsync(Arg.Is<Dictionary<string, object>>(e =>
            (string)e["auditId"] == EscrowAuditRepository.DeterministicAuditId("dispute", "2026-10-09T08:00:00.0000000Z")
            && (string)e["timestamp"] == "2026-10-09T08:00:00.0000000Z"
            && (string)e["action"] == "dispute" && (string)e["actor"] == FarmerId));
    }

    [Fact]
    public async Task FreezeForDeliveryDispute_AlreadyDisputedBeforeEsc07_WritesNoSecondDisputeRow()
    {
        // Disputed by the old code: its row sits at that write's own time, not at disputeCreatedAt,
        // and there is no disputeAuditAt marker. A row keyed on disputeCreatedAt would be a second one.
        var legacy = MakeOrderEscrow("disputed");
        legacy["disputeCreatedAt"] = "2026-10-09T08:00:00.0000000Z";
        legacy["disputedBy"] = FarmerId;
        _mockEscrowRepo.GetByIdAsync("escrow-order-order-1", true).Returns(legacy);

        var frozen = await _service.FreezeForDeliveryDisputeAsync(DeliveryId, "order-1", BuyerId, null);

        Assert.Equal(DeliveryDisputeFreeze.AlreadyDisputed, frozen.Outcome);
        await _mockAuditRepo.DidNotReceive().AppendIfAbsentAsync(Arg.Any<Dictionary<string, object>>());
        await _mockAuditRepo.DidNotReceive().AppendAsync(Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task FreezeForDeliveryDispute_AuditFailsAfterTheFreeze_TheRetryWritesTheSameRow()
    {
        // The freeze landed, then its audit write threw: the sync answers a retry. The retry finds
        // the escrow disputed and writes the row at the same deterministic key, never a second one.
        Dictionary<string, object>? written = null;
        _mockEscrowRepo.UpdateStatusAsync("escrow-order-order-1", Arg.Any<string>(), "disputed", "escrowed",
                Arg.Do<Dictionary<string, object>?>(f => written = f))
            .Returns(Task.CompletedTask);
        _mockEscrowRepo.GetByIdAsync("escrow-order-order-1", true).Returns(_ =>
        {
            if (written == null)
            {
                return MakeOrderEscrow("escrowed");
            }

            var disputed = MakeOrderEscrow("disputed");
            disputed["disputeCreatedAt"] = written["disputeCreatedAt"];
            disputed["disputeAuditAt"] = written["disputeAuditAt"];
            disputed["disputedBy"] = written["disputedBy"];
            return disputed;
        });
        var keys = new List<string>();
        var attempt = 0;
        _mockAuditRepo.AppendIfAbsentAsync(Arg.Do<Dictionary<string, object>>(e => keys.Add($"{e["auditId"]}@{e["timestamp"]}")))
            .Returns(_ => ++attempt == 1 ? throw new AmazonDynamoDBException("audit table down") : Task.FromResult(true));

        await Assert.ThrowsAsync<AmazonDynamoDBException>(() =>
            _service.FreezeForDeliveryDisputeAsync(DeliveryId, "order-1", BuyerId, "wet bags"));
        var retry = await _service.FreezeForDeliveryDisputeAsync(DeliveryId, "order-1", BuyerId, "wet bags");

        Assert.Equal(DeliveryDisputeFreeze.AlreadyDisputed, retry.Outcome);
        var createdAt = written!["disputeCreatedAt"].ToString()!;
        var key = $"{EscrowAuditRepository.DeterministicAuditId("dispute", createdAt)}@{createdAt}";
        Assert.Equal(new[] { key, key }, keys);
        await _mockEscrowRepo.Received(1).UpdateStatusAsync(
            Arg.Any<string>(), Arg.Any<string>(), "disputed", Arg.Any<string?>(), Arg.Any<Dictionary<string, object>?>());
    }

    [Fact]
    public async Task FreezeForDeliveryDispute_WritesNoVersion_TheRepositoryAddsIt()
    {
        _mockEscrowRepo.GetByIdAsync("escrow-order-order-1", true).Returns(MakeOrderEscrow("escrowed"));

        await _service.FreezeForDeliveryDisputeAsync(DeliveryId, "order-1", BuyerId, null);

        await _mockEscrowRepo.Received(1).UpdateStatusAsync("escrow-order-order-1", Arg.Any<string>(), "disputed", "escrowed",
            Arg.Is<Dictionary<string, object>>(f => !f.ContainsKey("version")));
    }

    [Fact]
    public async Task FreezeForDeliveryDispute_RefusalAlreadyAuditedToday_IsNotAuditedAgain()
    {
        // Clients before sync-protocol 1.12.0 resend a refused dispute on every reconnect.
        var queued = MakeOrderEscrow("escrowed");
        queued["manualPayout"] = "open";
        queued["manualPayoutOp"] = "release";
        _mockEscrowRepo.GetByIdAsync("escrow-order-order-1", true).Returns(queued);
        var auditId = $"audit-dispute_refused_manual_payout-{DeliveryId.Replace("-", "")}-{DateTime.UtcNow:yyyyMMdd}";
        _mockAuditRepo.GetAuditTrailAsync("escrow-order-order-1").Returns(new List<Dictionary<string, object>>
        {
            new() { { "auditId", auditId }, { "action", "dispute_refused_manual_payout" } }
        });

        var frozen = await _service.FreezeForDeliveryDisputeAsync(DeliveryId, "order-1", BuyerId, null);

        Assert.Equal(DeliveryDisputeFreeze.RefusedManualPayout, frozen.Outcome);
        await _mockAuditRepo.DidNotReceive().AppendAsync(Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task FreezeForDeliveryDispute_FirstRefusalOfTheDay_IsAuditedWithItsDailyKey()
    {
        var queued = MakeOrderEscrow("escrowed");
        queued["manualPayout"] = "open";
        _mockEscrowRepo.GetByIdAsync("escrow-order-order-1", true).Returns(queued);
        _mockAuditRepo.GetAuditTrailAsync("escrow-order-order-1").Returns(new List<Dictionary<string, object>>
        {
            // Yesterday's refusal of the same dispute does not count.
            new() { { "auditId", $"audit-dispute_refused_manual_payout-{DeliveryId.Replace("-", "")}-{DateTime.UtcNow.AddDays(-1):yyyyMMdd}" } }
        });

        await _service.FreezeForDeliveryDisputeAsync(DeliveryId, "order-1", BuyerId, null);

        await _mockAuditRepo.Received(1).AppendAsync(Arg.Is<Dictionary<string, object>>(e =>
            (string)e["auditId"] == $"audit-dispute_refused_manual_payout-{DeliveryId.Replace("-", "")}-{DateTime.UtcNow:yyyyMMdd}"
            && (string)e["action"] == "dispute_refused_manual_payout"));
    }

    [Fact]
    public async Task FreezeForDeliveryDispute_TrailUnreadable_StillAuditsTheRefusal()
    {
        _mockEscrowRepo.GetByIdAsync("escrow-order-order-1", true).Returns(MakeOrderEscrow("released"));
        _mockAuditRepo.GetAuditTrailAsync("escrow-order-order-1").ThrowsAsync(new AmazonDynamoDBException("denied"));

        await _service.FreezeForDeliveryDisputeAsync(DeliveryId, "order-1", BuyerId, null);

        await _mockAuditRepo.Received(1).AppendAsync(Arg.Is<Dictionary<string, object>>(e =>
            (string)e["action"] == "dispute_refused_not_held"));
    }

    [Fact]
    public async Task FreezeForDeliveryDispute_DisputedButLocked_IsRefused()
    {
        var escrow = MakeOrderEscrow("disputed");
        escrow["settlementLock"] = "release";
        _mockEscrowRepo.GetByIdAsync("escrow-order-order-1", true).Returns(escrow);

        var frozen = await _service.FreezeForDeliveryDisputeAsync(DeliveryId, "order-1", BuyerId, null);

        Assert.Equal(DeliveryDisputeFreeze.RefusedSettlementInFlight, frozen.Outcome);
        Assert.False(frozen.MayMirror);
    }

    [Fact]
    public async Task FreezeForDeliveryDispute_OrderEscrowOfAnotherDelivery_IsRefused()
    {
        _mockEscrowRepo.GetByIdAsync("escrow-order-order-1", true).Returns(MakeOrderEscrow("escrowed", deliveryId: "delivery-other"));

        var frozen = await _service.FreezeForDeliveryDisputeAsync(DeliveryId, "order-1", BuyerId, null);

        Assert.Equal(DeliveryDisputeFreeze.RefusedOtherDelivery, frozen.Outcome);
        await _mockEscrowRepo.DidNotReceive().UpdateStatusAsync(
            Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string?>(), Arg.Any<Dictionary<string, object>?>());
        await _mockAuditRepo.Received(1).AppendAsync(Arg.Is<Dictionary<string, object>>(e =>
            e["action"].ToString() == "dispute_refused_other_delivery"));
    }

    [Fact]
    public async Task FreezeForDeliveryDispute_NoEscrowAnywhere_ReturnsNoEscrow()
    {
        var frozen = await _service.FreezeForDeliveryDisputeAsync(DeliveryId, "order-1", BuyerId, null);

        Assert.Equal(DeliveryDisputeFreeze.NoEscrow, frozen.Outcome);
        Assert.False(frozen.MayMirror);
        await _mockEscrowRepo.Received(1).GetByDeliveryIdAsync(DeliveryId);
    }

    [Fact]
    public async Task FreezeForDeliveryDispute_IndexedEscrow_IsDecidedOnTheBaseRow()
    {
        // An orderless delivery (or an order paid through POST /escrow/initiate) finds its
        // escrow on the DeliveryIndex; the copy may lag, so the base row decides.
        _mockEscrowRepo.GetByDeliveryIdAsync(DeliveryId).Returns(MakeEscrowItem(status: "escrowed"));
        _mockEscrowRepo.GetByIdAsync("escrow-001", true).Returns(MakeEscrowItem(status: "released"));

        var frozen = await _service.FreezeForDeliveryDisputeAsync(DeliveryId, orderId: null, BuyerId, null);

        Assert.Equal(DeliveryDisputeFreeze.RefusedNotHeld, frozen.Outcome);
        Assert.Equal("released", frozen.EscrowStatus);
    }

    [Fact]
    public async Task FreezeForDeliveryDispute_LostToAnotherDispute_IsAlreadyDisputed()
    {
        _mockEscrowRepo.GetByIdAsync("escrow-order-order-1", true)
            .Returns(MakeOrderEscrow("escrowed"), MakeOrderEscrow("disputed"));
        _mockEscrowRepo.UpdateStatusAsync("escrow-order-order-1", Arg.Any<string>(), "disputed", "escrowed",
                Arg.Any<Dictionary<string, object>?>())
            .ThrowsAsync(new ConditionalCheckFailedException("moved"));

        var frozen = await _service.FreezeForDeliveryDisputeAsync(DeliveryId, "order-1", BuyerId, null);

        Assert.Equal(DeliveryDisputeFreeze.AlreadyDisputed, frozen.Outcome);
        await _mockAuditRepo.DidNotReceive().AppendIfAbsentAsync(Arg.Is<Dictionary<string, object>>(e =>
            e["action"].ToString() == "dispute"));
    }

    [Fact]
    public async Task FreezeForDeliveryDispute_ConditionFailsWithNothingInTheWay_Throws()
    {
        // Unknown outcome: the caller answers with a retry and writes nothing.
        _mockEscrowRepo.GetByIdAsync("escrow-order-order-1", true).Returns(MakeOrderEscrow("escrowed"));
        _mockEscrowRepo.UpdateStatusAsync("escrow-order-order-1", Arg.Any<string>(), "disputed", "escrowed",
                Arg.Any<Dictionary<string, object>?>())
            .ThrowsAsync(new ConditionalCheckFailedException("?"));

        await Assert.ThrowsAsync<ConditionalCheckFailedException>(() =>
            _service.FreezeForDeliveryDisputeAsync(DeliveryId, "order-1", BuyerId, null));
    }

    // ──────────────────────────────────────────────
    // ESC-07: DisputeAsync answers every lost race, never a 500
    // ──────────────────────────────────────────────

    [Theory]
    [InlineData("disputed", 409, "ESCROW_020")]
    [InlineData("released", 422, "ESCROW_INVALID_TRANSITION")]
    [InlineData("refunded", 422, "ESCROW_INVALID_TRANSITION")]
    [InlineData("escrowed", 409, "ESCROW_INVALID_TRANSITION")]
    public async Task DisputeAsync_LostRace_MapsTheLatestStatus_AndFreesTheKey(string latestStatus, int http, string code)
    {
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(MakeEscrowItem(status: "escrowed"));
        _mockEscrowRepo.GetByIdAsync("escrow-001", true).Returns(MakeEscrowItem(status: latestStatus));
        _mockEscrowRepo.UpdateStatusAsync("escrow-001", Arg.Any<string>(), "disputed", "escrowed",
                Arg.Any<Dictionary<string, object>?>())
            .ThrowsAsync(new ConditionalCheckFailedException("moved"));

        var result = await _service.DisputeAsync(MakeDisputeRequest(), BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal(http, result.Error!.HttpStatus);
        Assert.Equal(code, result.Error.Code);
        await _mockIdempotencyRepo.Received(1).DeleteAsync(MakeDisputeRequest().IdempotencyKey);
        await _mockIdempotencyRepo.DidNotReceive().UpdateAsync(Arg.Any<string>(), "completed");
    }

    [Fact]
    public async Task DisputeAsync_AuditsAtTheDeterministicKeyOfItsDisputeCreatedAt()
    {
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(MakeEscrowItem(status: "escrowed"));
        Dictionary<string, object>? written = null;
        _mockEscrowRepo.UpdateStatusAsync("escrow-001", Arg.Any<string>(), "disputed", "escrowed",
                Arg.Do<Dictionary<string, object>?>(f => written = f))
            .Returns(Task.CompletedTask);

        var result = await _service.DisputeAsync(MakeDisputeRequest(), BuyerId);

        Assert.True(result.IsSuccess);
        Assert.False(written!.ContainsKey("version"));
        var createdAt = written["disputeCreatedAt"].ToString()!;
        Assert.Equal(createdAt, written["disputeAuditAt"].ToString());
        await _mockAuditRepo.Received(1).AppendIfAbsentAsync(Arg.Is<Dictionary<string, object>>(e =>
            (string)e["auditId"] == EscrowAuditRepository.DeterministicAuditId("dispute", createdAt)
            && (string)e["action"] == "dispute"));
    }

    [Fact]
    public async Task DisputeAsync_RetryAfterTheFreeze_RepairsTheAuditRowAndTheMirror()
    {
        // The first request froze the escrow and then failed (its audit write or mirror never
        // landed). The party's retry is refused as a second dispute (409 ESCROW_020) but finishes both.
        var escrowItem = MakeEscrowItem(status: "disputed");
        escrowItem["orderId"] = "order-1";
        escrowItem["disputeCreatedAt"] = "2026-10-09T08:00:00.0000000Z";
        escrowItem["disputeAuditAt"] = "2026-10-09T08:00:00.0000000Z";
        escrowItem["disputedBy"] = BuyerId;
        escrowItem["disputeReason"] = "damaged_goods";
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);
        var deliveryRepo = Substitute.For<IDeliveryRepository>();
        deliveryRepo.TryMarkDisputedAsync(DeliveryId, BuyerId, "damaged_goods").Returns(true);
        var orderRepo = Substitute.For<IOrderRepository>();
        orderRepo.GetByIdAsync("order-1", true).Returns(MakeOrder("order-1", "delivered", 2));
        orderRepo.UpdateAsync("order-1", Arg.Any<Dictionary<string, object>>(), 2).Returns(OrderWriteOk("order-1"));

        var result = await CreateServiceWithDeliveryAndOrderRepo(deliveryRepo, orderRepo)
            .DisputeAsync(MakeDisputeRequest(), BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal(409, result.Error!.HttpStatus);
        Assert.Equal("ESCROW_020", result.Error.Code);
        await _mockAuditRepo.Received(1).AppendIfAbsentAsync(Arg.Is<Dictionary<string, object>>(e =>
            (string)e["auditId"] == EscrowAuditRepository.DeterministicAuditId("dispute", "2026-10-09T08:00:00.0000000Z")));
        await deliveryRepo.Received(1).TryMarkDisputedAsync(DeliveryId, BuyerId, "damaged_goods");
        await orderRepo.Received(1).UpdateAsync("order-1",
            Arg.Is<Dictionary<string, object>>(d => d["status"].ToString() == "disputed"), 2);
    }

    [Fact]
    public async Task DisputeAsync_RepairThatThrows_StillAnswers409Escrow020()
    {
        // The repair is best-effort: a failing audit write never turns the refusal into a 500.
        var escrowItem = MakeEscrowItem(status: "disputed");
        escrowItem["disputeAuditAt"] = "2026-10-09T08:00:00.0000000Z";
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);
        _mockAuditRepo.AppendIfAbsentAsync(Arg.Any<Dictionary<string, object>>())
            .ThrowsAsync(new AmazonDynamoDBException("audit table down"));

        var result = await _service.DisputeAsync(MakeDisputeRequest(), BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal(409, result.Error!.HttpStatus);
        Assert.Equal("ESCROW_020", result.Error.Code);
    }

    [Fact]
    public async Task DisputeAsync_RetryOnAQueuedDisputedEscrow_RepairsNothing()
    {
        var escrowItem = MakeEscrowItem(status: "disputed");
        escrowItem["disputeCreatedAt"] = "2026-10-09T08:00:00.0000000Z";
        escrowItem["manualPayout"] = "open";
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);
        var deliveryRepo = Substitute.For<IDeliveryRepository>();

        var result = await CreateServiceWithDeliveryRepo(deliveryRepo).DisputeAsync(MakeDisputeRequest(), BuyerId);

        Assert.Equal("ESCROW_020", result.Error!.Code);
        await _mockAuditRepo.DidNotReceive().AppendIfAbsentAsync(Arg.Any<Dictionary<string, object>>());
        await deliveryRepo.DidNotReceive().TryMarkDisputedAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string?>());
    }

    // ──────────────────────────────────────────────
    // ESC-07: the dispute mirror (order and delivery follow a frozen escrow)
    // ──────────────────────────────────────────────

    [Fact]
    public async Task DisputeAsync_MirrorAuditsEveryHop_AndAdvancesAnOrderLeftBehind()
    {
        // The order lagged at in_transit behind its delivered delivery: it is advanced to
        // delivered, then disputed, and each hop (and the delivery's) gets a tx-audit row.
        var escrowItem = MakeEscrowItem(status: "escrowed");
        escrowItem["orderId"] = "order-1";
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);
        var deliveryRepo = Substitute.For<IDeliveryRepository>();
        deliveryRepo.TryMarkDisputedAsync(DeliveryId, BuyerId, "damaged_goods").Returns(true);
        deliveryRepo.GetByIdAsync(DeliveryId, true).Returns(new Dictionary<string, object>
        {
            { "deliveryId", DeliveryId }, { "status", "disputed" }
        });
        var orderRepo = Substitute.For<IOrderRepository>();
        orderRepo.GetByIdAsync("order-1", true).Returns(MakeOrder("order-1", "in_transit", 4));
        orderRepo.UpdateAsync("order-1", Arg.Is<Dictionary<string, object>>(d => d["status"].ToString() == "delivered"), 4)
            .Returns(AuthResult<Dictionary<string, object>>.Success(MakeOrder("order-1", "delivered", 5)));
        orderRepo.UpdateAsync("order-1", Arg.Is<Dictionary<string, object>>(d => d["status"].ToString() == "disputed"), 5)
            .Returns(OrderWriteOk("order-1"));
        var txRepo = Substitute.For<ITransactionAuditRepository>();
        var service = new EscrowService(_mockEscrowRepo, _mockAuditRepo, _mockIdempotencyRepo, _mockTelebirrGateway,
            _mockUserRepo, orderRepo, deliveryRepo, transactionAuditRepo: txRepo);

        var result = await service.DisputeAsync(MakeDisputeRequest(), BuyerId);

        Assert.True(result.IsSuccess);
        await orderRepo.Received(1).UpdateAsync("order-1",
            Arg.Is<Dictionary<string, object>>(d => d["status"].ToString() == "disputed"), 5);
        await txRepo.Received(1).AppendAsync(Arg.Is<Dictionary<string, object>>(e =>
            e["entityType"].ToString() == "delivery" && e["action"].ToString() == "dispute"
            && e["transactionId"].ToString() == "order-1" && e["actor"].ToString() == "system"));
        await txRepo.Received(1).AppendAsync(Arg.Is<Dictionary<string, object>>(e =>
            e["entityType"].ToString() == "order" && e["action"].ToString() == "order_updated"
            && e["fromState"].ToString() == "in_transit" && e["toState"].ToString() == "delivered"));
        await txRepo.Received(1).AppendAsync(Arg.Is<Dictionary<string, object>>(e =>
            e["entityType"].ToString() == "order" && e["action"].ToString() == "dispute"
            && e["fromState"].ToString() == "delivered" && e["toState"].ToString() == "disputed"));
        await AssertNoPropagationFailureAudited();
    }

    [Fact]
    public async Task DisputeAsync_PreDeliveryOrder_IsNotAdvanced()
    {
        // FUP-16: a dispute before delivery freezes the money only; the order stays where it is.
        var escrowItem = MakeEscrowItem(status: "escrowed");
        escrowItem["orderId"] = "order-1";
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);
        var deliveryRepo = Substitute.For<IDeliveryRepository>();
        deliveryRepo.GetByIdAsync(DeliveryId, true).Returns(new Dictionary<string, object>
        {
            { "deliveryId", DeliveryId }, { "status", "inTransit" }
        });
        var orderRepo = Substitute.For<IOrderRepository>();
        orderRepo.GetByIdAsync("order-1", true).Returns(MakeOrder("order-1", "in_transit", 4));

        var result = await CreateServiceWithDeliveryAndOrderRepo(deliveryRepo, orderRepo)
            .DisputeAsync(MakeDisputeRequest(), BuyerId);

        Assert.True(result.IsSuccess);
        await orderRepo.DidNotReceive().UpdateAsync(Arg.Any<string>(), Arg.Any<Dictionary<string, object>>(), Arg.Any<int>());
        await AssertNoPropagationFailureAudited();
    }

    [Fact]
    public async Task DisputeAsync_EscrowWithoutDelivery_FindsItThroughTheOrder()
    {
        // An order escrow not linked yet carries no deliveryId: the order's active delivery is used.
        var escrowItem = MakeEscrowItem(status: "escrowed");
        escrowItem.Remove("deliveryId");
        escrowItem["orderId"] = "order-1";
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);
        var deliveryRepo = Substitute.For<IDeliveryRepository>();
        deliveryRepo.TryMarkDisputedAsync("delivery-active", BuyerId, "damaged_goods").Returns(true);
        var orderRepo = Substitute.For<IOrderRepository>();
        var order = MakeOrder("order-1", "delivered", 2);
        order["activeDeliveryId"] = "delivery-active";
        orderRepo.GetByIdAsync("order-1", true).Returns(order);
        orderRepo.UpdateAsync("order-1", Arg.Any<Dictionary<string, object>>(), 2).Returns(OrderWriteOk("order-1"));

        var result = await CreateServiceWithDeliveryAndOrderRepo(deliveryRepo, orderRepo)
            .DisputeAsync(MakeDisputeRequest(), BuyerId);

        Assert.True(result.IsSuccess);
        await deliveryRepo.Received(1).TryMarkDisputedAsync("delivery-active", BuyerId, "damaged_goods");
    }

    [Fact]
    public async Task MirrorDispute_WithoutMarkDelivery_LeavesTheDeliveryWrite_ToTheCaller()
    {
        var deliveryRepo = Substitute.For<IDeliveryRepository>();
        deliveryRepo.GetByIdAsync(DeliveryId, true).Returns(new Dictionary<string, object>
        {
            { "deliveryId", DeliveryId }, { "status", "disputed" }
        });
        var orderRepo = Substitute.For<IOrderRepository>();
        orderRepo.GetByIdAsync("order-1", true).Returns(MakeOrder("order-1", "delivered", 2));
        orderRepo.UpdateAsync("order-1", Arg.Any<Dictionary<string, object>>(), 2).Returns(OrderWriteOk("order-1"));

        var legs = await CreateServiceWithDeliveryAndOrderRepo(deliveryRepo, orderRepo)
            .MirrorDisputeAsync("escrow-001", "order-1", DeliveryId, BuyerId, "wet bags", markDelivery: false);

        Assert.Null(legs);
        await deliveryRepo.DidNotReceive().TryMarkDisputedAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string?>());
        await orderRepo.Received(1).UpdateAsync("order-1",
            Arg.Is<Dictionary<string, object>>(d => d["status"].ToString() == "disputed"), 2);
    }

    [Fact]
    public async Task DisputeAsync_ExpiredWindow_ReturnsEscrow018()
    {
        var escrowItem = MakeEscrowItem(status: "escrowed");
        // Delivery confirmed 3 days ago — well past 48h window
        escrowItem["deliveryConfirmedAt"] = DateTime.UtcNow.AddDays(-3).ToString("o");

        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        var request = new DisputeEscrowRequest
        {
            EscrowId = "escrow-001",
            DisputedBy = BuyerId,
            Reason = "damaged_goods",
            IdempotencyKey = $"{BuyerId}:escrow-001:dispute:1708171200000"
        };

        var result = await _service.DisputeAsync(request, BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_018", result.Error!.Code);
        Assert.Equal(400, result.Error.HttpStatus);
    }

    [Fact]
    public async Task DisputeAsync_InvalidReason_ReturnsEscrow017()
    {
        var escrowItem = MakeEscrowItem(status: "escrowed");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        var request = new DisputeEscrowRequest
        {
            EscrowId = "escrow-001",
            DisputedBy = BuyerId,
            Reason = "invalid_reason_here",
            IdempotencyKey = $"{BuyerId}:escrow-001:dispute:1708171200000"
        };

        var result = await _service.DisputeAsync(request, BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_017", result.Error!.Code);
        Assert.Equal(400, result.Error.HttpStatus);
    }

    [Fact]
    public async Task DisputeAsync_NotPartyToEscrow_ReturnsEscrow019()
    {
        var escrowItem = MakeEscrowItem(status: "escrowed");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        var request = new DisputeEscrowRequest
        {
            EscrowId = "escrow-001",
            DisputedBy = "random-user",
            Reason = "damaged_goods",
            IdempotencyKey = $"random-user:escrow-001:dispute:1708171200000"
        };

        var result = await _service.DisputeAsync(request, "random-user");

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_019", result.Error!.Code);
        Assert.Equal(403, result.Error.HttpStatus);
    }

    [Fact]
    public async Task DisputeAsync_DuplicateDispute_ReturnsEscrow020()
    {
        var escrowItem = MakeEscrowItem(status: "escrowed");
        escrowItem["disputeId"] = "dispute-existing";

        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        var request = new DisputeEscrowRequest
        {
            EscrowId = "escrow-001",
            DisputedBy = BuyerId,
            Reason = "damaged_goods",
            IdempotencyKey = $"{BuyerId}:escrow-001:dispute:1708171200000"
        };

        var result = await _service.DisputeAsync(request, BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_020", result.Error!.Code);
        Assert.Equal(409, result.Error.HttpStatus);
    }

    [Fact]
    public async Task DisputeAsync_InvalidState_ReturnsInvalidTransition()
    {
        var escrowItem = MakeEscrowItem(status: "completed");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        var request = new DisputeEscrowRequest
        {
            EscrowId = "escrow-001",
            DisputedBy = BuyerId,
            Reason = "damaged_goods",
            IdempotencyKey = $"{BuyerId}:escrow-001:dispute:1708171200000"
        };

        var result = await _service.DisputeAsync(request, BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_INVALID_TRANSITION", result.Error!.Code);
        Assert.Equal(422, result.Error.HttpStatus);
    }

    [Fact]
    public async Task DisputeAsync_DisputedByMismatchJwt_ReturnsEscrow019()
    {
        var escrowItem = MakeEscrowItem(status: "escrowed");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        var request = new DisputeEscrowRequest
        {
            EscrowId = "escrow-001",
            DisputedBy = BuyerId,
            Reason = "damaged_goods",
            IdempotencyKey = $"{BuyerId}:escrow-001:dispute:1708171200000"
        };

        // authenticatedUserId is different from disputedBy
        var result = await _service.DisputeAsync(request, "attacker-user");

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_019", result.Error!.Code);
        Assert.Equal(403, result.Error.HttpStatus);
    }

    // ──────────────────────────────────────────────
    // RefundAsync
    // ──────────────────────────────────────────────

    [Fact]
    public async Task RefundAsync_FromEscrowed_ReturnsRefunded()
    {
        var escrowItem = MakeEscrowItem(status: "escrowed");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        var request = new RefundEscrowRequest
        {
            EscrowId = "escrow-001",
            Trigger = "delivery_timeout",
            Reason = "Expired.",
            IdempotencyKey = $"system:escrow-001:refund:1708257600000"
        };

        var result = await _service.RefundAsync(request, "system");

        Assert.True(result.IsSuccess);
        Assert.Equal("refunded", result.Value!.Status);
        Assert.Equal(15_000m, result.Value.RefundAmount);
        // SIM-29: the refunded write leaves the version to the repository's ADD.
        await _mockEscrowRepo.Received(1).UpdateStatusAsync("escrow-001", Arg.Any<string>(), "refunded", "escrowed",
            Arg.Is<Dictionary<string, object>>(f => f.ContainsKey("refundedAt") && !f.ContainsKey("version")));
    }

    [Fact]
    public async Task RefundAsync_FromResolvedDispute_BuyerWins_ReturnsRefunded()
    {
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(MakeResolvedDispute("buyer_wins"));

        var result = await CreateResolverService().RefundAsync(DisputeRefundRequest(), "resolver", role: "admin");

        Assert.True(result.IsSuccess);
        Assert.Equal("refunded", result.Value!.Status);
        await _mockEscrowRepo.Received(1).TryAcquireSettlementLockAsync(
            "escrow-001", Arg.Any<string>(), "refund", "dispute_resolved");
        await _mockEscrowRepo.Received(1).UpdateStatusAsync(
            "escrow-001", Arg.Any<string>(), "refunded", "dispute_resolved", Arg.Any<Dictionary<string, object>?>());
    }

    [Fact]
    public async Task RefundAsync_FromDisputed_IsRefusedUntilAVerdictIsRecorded()
    {
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(MakeEscrowItem(status: "disputed"));

        var result = await CreateResolverService().RefundAsync(DisputeRefundRequest(), "resolver", role: "admin");

        Assert.Equal(422, result.Error!.HttpStatus);
        Assert.Equal("ESCROW_INVALID_TRANSITION", result.Error.Code);
        await _mockTelebirrGateway.DidNotReceive().RefundFundsAsync(Arg.Any<RefundFundsRequest>());
    }

    [Fact]
    public async Task RefundAsync_InvalidState_ReturnsInvalidTransition()
    {
        var escrowItem = MakeEscrowItem(status: "completed");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        var request = new RefundEscrowRequest
        {
            EscrowId = "escrow-001",
            Trigger = "admin_override",
            IdempotencyKey = $"admin:escrow-001:refund:1708257600000"
        };

        var result = await _service.RefundAsync(request, "system");

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_INVALID_TRANSITION", result.Error!.Code);
        Assert.Equal(422, result.Error.HttpStatus);
    }

    [Fact]
    public async Task RefundAsync_TelebirrFailure_ReturnsEscrow013()
    {
        var escrowItem = MakeEscrowItem(status: "escrowed");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        _mockTelebirrGateway.RefundFundsAsync(Arg.Any<RefundFundsRequest>())
            .Returns(new RefundFundsResponse
            {
                Success = false,
                ErrorMessage = "Refund failed."
            });

        var request = new RefundEscrowRequest
        {
            EscrowId = "escrow-001",
            Trigger = "delivery_timeout",
            IdempotencyKey = $"system:escrow-001:refund:1708257600000"
        };

        var result = await _service.RefundAsync(request, "system");

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_013", result.Error!.Code);
        Assert.Equal(502, result.Error.HttpStatus);
    }

    [Fact]
    public async Task RefundAsync_TelebirrFailure_DeletesIdempotencyKeyNotMarkFailed()
    {
        // C-1: same retryability guarantee as release — a transient refund
        // failure deletes the idempotency record so the retry isn't 409'd.
        var escrowItem = MakeEscrowItem(status: "escrowed");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        _mockTelebirrGateway.RefundFundsAsync(Arg.Any<RefundFundsRequest>())
            .Returns(new RefundFundsResponse { Success = false, ErrorMessage = "Refund failed." });

        var request = new RefundEscrowRequest
        {
            EscrowId = "escrow-001",
            Trigger = "delivery_timeout",
            IdempotencyKey = "system:escrow-001:refund:1708257600000"
        };

        var result = await _service.RefundAsync(request, "system");

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_013", result.Error!.Code);
        await _mockIdempotencyRepo.Received(1).DeleteAsync(request.IdempotencyKey);
        await _mockIdempotencyRepo.DidNotReceive().UpdateAsync(Arg.Any<string>(), "failed");
    }

    // ──────────────────────────────────────────────
    // GetByIdAsync
    // ──────────────────────────────────────────────

    [Fact]
    public async Task GetByIdAsync_AsBuyer_ReturnsEscrowDto()
    {
        var escrowItem = MakeEscrowItem();
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        var result = await _service.GetByIdAsync("escrow-001", BuyerId);

        Assert.True(result.IsSuccess);
        Assert.Equal("escrow-001", result.Value!.EscrowId);
        Assert.Equal(BuyerId, result.Value.BuyerId);
        Assert.Equal(FarmerId, result.Value.FarmerId);
        Assert.Equal(15_000m, result.Value.Amount);
    }

    [Fact]
    public async Task GetByIdAsync_AsFarmer_ReturnsEscrowDto()
    {
        var escrowItem = MakeEscrowItem();
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        var result = await _service.GetByIdAsync("escrow-001", FarmerId);

        Assert.True(result.IsSuccess);
        Assert.Equal("escrow-001", result.Value!.EscrowId);
    }

    [Fact]
    public async Task GetByIdAsync_NotFound_ReturnsEscrow016()
    {
        _mockEscrowRepo.GetByIdAsync("escrow-999").Returns((Dictionary<string, object>?)null);

        var result = await _service.GetByIdAsync("escrow-999", BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_016", result.Error!.Code);
        Assert.Equal(404, result.Error.HttpStatus);
    }

    [Fact]
    public async Task GetByIdAsync_Unauthorized_ReturnsEscrow022()
    {
        var escrowItem = MakeEscrowItem();
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        var result = await _service.GetByIdAsync("escrow-001", "random-user");

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_022", result.Error!.Code);
        Assert.Equal(403, result.Error.HttpStatus);
    }

    // ──────────────────────────────────────────────
    // GetByDeliveryAsync (F-33)
    // ──────────────────────────────────────────────

    [Fact]
    public async Task GetByDeliveryAsync_AsBuyer_ReturnsEscrowDto()
    {
        var escrowItem = MakeEscrowItem();
        _mockEscrowRepo.GetByDeliveryIdAsync("delivery-001").Returns(escrowItem);

        var result = await _service.GetByDeliveryAsync("delivery-001", BuyerId);

        Assert.True(result.IsSuccess);
        Assert.Equal("escrow-001", result.Value!.EscrowId);
        Assert.Equal(BuyerId, result.Value.BuyerId);
    }

    [Fact]
    public async Task GetByDeliveryAsync_AsFarmer_ReturnsEscrowDto()
    {
        var escrowItem = MakeEscrowItem();
        _mockEscrowRepo.GetByDeliveryIdAsync("delivery-001").Returns(escrowItem);

        var result = await _service.GetByDeliveryAsync("delivery-001", FarmerId);

        Assert.True(result.IsSuccess);
        Assert.Equal("escrow-001", result.Value!.EscrowId);
    }

    [Fact]
    public async Task GetByDeliveryAsync_NotFound_ReturnsEscrow016()
    {
        _mockEscrowRepo.GetByDeliveryIdAsync("delivery-999")
            .Returns((Dictionary<string, object>?)null);

        var result = await _service.GetByDeliveryAsync("delivery-999", BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_016", result.Error!.Code);
        Assert.Equal(404, result.Error.HttpStatus);
    }

    [Fact]
    public async Task GetByDeliveryAsync_AsBoundTrucker_ReturnsEscrowDto()
    {
        // SIM-15: the trucker the order was bound to is a party (paid the transport leg).
        var escrowItem = MakeEscrowItem();
        escrowItem["truckerId"] = "trucker-789";
        escrowItem["truckerPayout"] = 1_000m;
        _mockEscrowRepo.GetByDeliveryIdAsync("delivery-001").Returns(escrowItem);

        var result = await _service.GetByDeliveryAsync("delivery-001", "trucker-789", "trucker");

        Assert.True(result.IsSuccess);
        Assert.Equal("trucker-789", result.Value!.TruckerId);
        Assert.Equal(1_000m, result.Value.TruckerPayout);
    }

    [Fact]
    public async Task GetByIdAsync_AsBoundTrucker_ReturnsEscrowDto()
    {
        var escrowItem = MakeEscrowItem();
        escrowItem["truckerId"] = "trucker-789";
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        var result = await _service.GetByIdAsync("escrow-001", "trucker-789", "trucker");

        Assert.True(result.IsSuccess);
        Assert.Equal("escrow-001", result.Value!.EscrowId);
    }

    [Fact]
    public async Task GetByIdAsync_OtherTrucker_ReturnsEscrow022()
    {
        var escrowItem = MakeEscrowItem();
        escrowItem["truckerId"] = "trucker-789";
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        var result = await _service.GetByIdAsync("escrow-001", "trucker-000", "trucker");

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_022", result.Error!.Code);
    }

    [Fact]
    public async Task GetByDeliveryAsync_NonParty_ReturnsEscrow022()
    {
        var escrowItem = MakeEscrowItem();
        _mockEscrowRepo.GetByDeliveryIdAsync("delivery-001").Returns(escrowItem);

        // A trucker (or any non-party) must not read a delivery's escrow.
        var result = await _service.GetByDeliveryAsync("delivery-001", "trucker-xyz");

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_022", result.Error!.Code);
        Assert.Equal(403, result.Error.HttpStatus);
    }

    // ──────────────────────────────────────────────
    // GetHistoryAsync
    // ──────────────────────────────────────────────

    [Fact]
    public async Task GetHistoryAsync_AsBuyer_QueriesBuyerIndex()
    {
        var items = new List<Dictionary<string, object>> { MakeEscrowItem() };
        _mockEscrowRepo.QueryByBuyerAsync(BuyerId, null, 20, null)
            .Returns((items, (Dictionary<string, AttributeValue>?)null));

        var result = await _service.GetHistoryAsync(BuyerId, null, null, null, null, 20, null);

        Assert.True(result.IsSuccess);
        Assert.Single(result.Value!.Escrows);
        Assert.False(result.Value.HasMore);
    }

    [Fact]
    public async Task GetHistoryAsync_AsFarmer_QueriesFarmerIndex()
    {
        var items = new List<Dictionary<string, object>> { MakeEscrowItem() };
        _mockEscrowRepo.QueryByFarmerAsync(FarmerId, null, 20, null)
            .Returns((items, (Dictionary<string, AttributeValue>?)null));

        var result = await _service.GetHistoryAsync(FarmerId, null, "farmer", null, null, 20, null);

        Assert.True(result.IsSuccess);
        Assert.Single(result.Value!.Escrows);
        await _mockEscrowRepo.Received(1).QueryByFarmerAsync(FarmerId, null, 20, null);
        await _mockEscrowRepo.DidNotReceive().QueryByBuyerAsync(Arg.Any<string>(), Arg.Any<string?>(),
            Arg.Any<int>(), Arg.Any<Dictionary<string, AttributeValue>?>());
    }

    [Fact]
    public async Task GetHistoryAsync_AsTrucker_QueriesTruckerIndex()
    {
        // SIM-15: role=trucker reads the TruckerStatusIndex and maps the trucker leg.
        var item = MakeEscrowItem(amount: 16_000m, commission: 375m, farmerPayout: 14_625m);
        item["truckerId"] = "trucker-789";
        item["truckerPayout"] = 1_000m;
        item["buyerName"] = "Mekonnen";
        _mockEscrowRepo.QueryByTruckerAsync("trucker-789", "escrowed", 20, null)
            .Returns((new List<Dictionary<string, object>> { item }, (Dictionary<string, AttributeValue>?)null));

        var result = await _service.GetHistoryAsync("trucker-789", "escrowed", "trucker", null, null, 20, null);

        Assert.True(result.IsSuccess);
        var summary = Assert.Single(result.Value!.Escrows);
        Assert.Equal("trucker-789", summary.TruckerId);
        Assert.Equal(1_000m, summary.TruckerPayout);
        Assert.Equal(14_625m, summary.FarmerPayout);
        // The trucker faces the buyer, like the farmer does.
        Assert.Equal("Mekonnen", summary.CounterpartyName);
        // The view reconciles: amount = farmer + trucker + commission.
        Assert.Equal(summary.Amount, summary.FarmerPayout + summary.TruckerPayout!.Value + summary.Commission);
        await _mockEscrowRepo.DidNotReceive().QueryByBuyerAsync(Arg.Any<string>(), Arg.Any<string?>(),
            Arg.Any<int>(), Arg.Any<Dictionary<string, AttributeValue>?>());
        await _mockEscrowRepo.DidNotReceive().QueryByFarmerAsync(Arg.Any<string>(), Arg.Any<string?>(),
            Arg.Any<int>(), Arg.Any<Dictionary<string, AttributeValue>?>());
    }

    [Fact]
    public async Task GetHistoryAsync_AsFarmer_IncludesOrderFundedSelfPickupEscrow()
    {
        // A self-pickup order's escrow is order-funded: no delivery yet, no trucker.
        // Nothing in the history path may drop it (SIM-16).
        var item = MakeEscrowItem();
        item.Remove("deliveryId");
        item["orderId"] = "order-sp-1";
        item["source"] = "order";
        _mockEscrowRepo.QueryByFarmerAsync(FarmerId, null, 20, null)
            .Returns((new List<Dictionary<string, object>> { item }, (Dictionary<string, AttributeValue>?)null));

        var result = await _service.GetHistoryAsync(FarmerId, null, "farmer", null, null, 20, null);

        Assert.True(result.IsSuccess);
        var summary = Assert.Single(result.Value!.Escrows);
        Assert.Equal("order-sp-1", summary.OrderId);
        Assert.Equal("", summary.DeliveryId);
        Assert.Null(summary.TruckerId);
        Assert.Equal(14_625m, summary.FarmerPayout);
    }

    [Theory]
    [InlineData(null, false)]
    [InlineData("order_transport_failed", true)]
    public void MapToEscrowSummaryDto_HoldAtItsCap_IsNotRefundPending_UntilARefundIsScheduled(
        string? refundReason, bool expected)
    {
        // ESC-06: a capped hold keeps its past expiry while an admin decides; only a scheduled
        // refund (the buyer cancelled) makes it read as money on its way back.
        var item = MakeEscrowItem(status: "escrowed");
        item["expiresAt"] = "2020-01-01T00:00:00Z";
        item["holdCapReachedAt"] = "2020-01-01T00:00:00Z";
        if (refundReason != null)
        {
            item["refundReason"] = refundReason;
        }

        Assert.Equal(expected, EscrowService.MapToEscrowSummaryDto(item, isBuyer: false).RefundPending);
        Assert.Equal(expected, EscrowService.MapToEscrowDto(item).RefundPending);
    }

    [Theory]
    [InlineData("escrowed", "order_cancelled", "2099-01-01T00:00:00Z", true)]
    [InlineData("escrowed", null, "2020-01-01T00:00:00Z", true)]
    [InlineData("escrowed", null, "2099-01-01T00:00:00Z", false)]
    [InlineData("refunded", "order_cancelled", "2020-01-01T00:00:00Z", false)]
    [InlineData("released", null, "2020-01-01T00:00:00Z", false)]
    public void MapToEscrowSummaryDto_RefundPending_OnlyWhileHeldMoneyIsGoingBack(
        string status, string? refundReason, string expiresAt, bool expected)
    {
        // SIM-20: a cancelled order's escrow stays "escrowed" until the sweep runs;
        // it must not read as funds held safely.
        var item = MakeEscrowItem(status: status);
        item["expiresAt"] = expiresAt;
        if (refundReason != null)
        {
            item["refundReason"] = refundReason;
        }

        var summary = EscrowService.MapToEscrowSummaryDto(item, isBuyer: false);
        var dto = EscrowService.MapToEscrowDto(item);

        Assert.Equal(expected, summary.RefundPending);
        Assert.Equal(expected, dto.RefundPending);
        Assert.Equal(expiresAt, summary.ExpiresAt);
        Assert.Equal(refundReason, summary.RefundReason);
        Assert.Equal(refundReason, dto.RefundReason);
        Assert.Null(summary.DeliveryConfirmedAt);
    }

    [Theory]
    [InlineData(null, false)]
    [InlineData("admin_refund", true)]
    public void MapToEscrowSummaryDto_ConfirmedHoldPastItsExpiry_IsNotRefundPending_UnlessARefundIsScheduled(
        string? refundReason, bool expected)
    {
        // FUP-97: a confirmed delivery's money waits for its release (the dispute window, then the
        // FRD-13 payout delay), which can end after the expiry; the refund sweep never takes it.
        // A refund decided on it anyway (an admin refund) is still on its way back.
        var item = MakeEscrowItem(status: "escrowed");
        item["deliveryConfirmedAt"] = "2020-01-01T00:00:00Z";
        item["disputeWindowEndsAt"] = "2020-01-03T00:00:00Z";
        item["expiresAt"] = "2020-01-02T00:00:00Z";
        item[PayoutDelayPolicy.ReleaseNotBeforeField] = "2099-01-01T00:00:00Z";
        if (refundReason != null)
        {
            item["refundReason"] = refundReason;
        }

        var buyerRow = EscrowService.MapToEscrowSummaryDto(item, isBuyer: true);
        var payeeRow = EscrowService.MapToEscrowSummaryDto(item, isBuyer: false);
        var dto = EscrowService.MapToEscrowDto(item);

        Assert.Equal(expected, buyerRow.RefundPending);
        Assert.Equal(expected, payeeRow.RefundPending);
        Assert.Equal(expected, dto.RefundPending);
        // Every party's row says the delivery is confirmed, so an offline client skips its expiry too.
        Assert.Equal("2020-01-01T00:00:00Z", buyerRow.DeliveryConfirmedAt);
        Assert.Equal("2020-01-01T00:00:00Z", payeeRow.DeliveryConfirmedAt);
        Assert.Equal("2020-01-01T00:00:00Z", dto.DeliveryConfirmedAt);
        // The payee's payout date is still sent next to it.
        Assert.Equal("2099-01-01T00:00:00Z", payeeRow.ReleaseNotBefore);
    }

    [Theory]
    [InlineData("refund", "2020-01-02T00:00:00Z", true)]
    [InlineData("refund", "2099-01-02T00:00:00Z", true)]
    [InlineData("release", "2020-01-02T00:00:00Z", false)]
    public void MapToEscrowDto_ConfirmedHoldWithAnAdminRefundParkedInTheManualQueue_IsRefundPending(
        string op, string expiresAt, bool expected)
    {
        // FUP-97 review: an admin refund of a delivered order whose gateway outcome is unknown arms no
        // refundReason and parks in the manual payout queue; its money is on its way back to the buyer.
        var item = MakeEscrowItem(status: "escrowed");
        item["deliveryConfirmedAt"] = "2020-01-01T00:00:00Z";
        item["expiresAt"] = expiresAt;
        item[ManualPayoutFields.Marker] = ManualPayoutFields.MarkerOpen;
        item[ManualPayoutFields.Op] = op;

        Assert.Equal(expected, EscrowService.MapToEscrowDto(item).RefundPending);
        Assert.Equal(expected, EscrowService.MapToEscrowSummaryDto(item, isBuyer: true).RefundPending);
        Assert.Equal(expected, EscrowService.MapToEscrowSummaryDto(item, isBuyer: false).RefundPending);
    }

    [Fact]
    public void MapToEscrowSummaryDto_BlankDeliveryConfirmedAt_IsUnconfirmed_SoAPastExpiryIsRefundPending()
    {
        // FUP-97: the same reading as the refund arm's condition, where an empty stamp is no confirm.
        var item = MakeEscrowItem(status: "escrowed");
        item["deliveryConfirmedAt"] = "";
        item["expiresAt"] = "2020-01-02T00:00:00Z";

        Assert.True(EscrowService.MapToEscrowSummaryDto(item, isBuyer: true).RefundPending);
        Assert.True(EscrowService.MapToEscrowDto(item).RefundPending);
    }

    [Theory]
    [InlineData("held", false)]
    [InlineData("refunded", true)]
    public void MapToEscrowDto_ConfirmedLedgerEscrowPastItsExpiry_IsRefundPending_OnlyWhenItsCropLegIsRefunded(
        string cropLeg, bool expected)
    {
        // FUP-97 on a ledger escrow (ESC-20): the expiry of a confirmed hold is no refund, a refund the
        // ledger decided is.
        var item = MakeEscrowItem(status: "escrowed");
        item[LedgerEscrowFields.SettlementModel] = LedgerEscrowFields.ModelLedger;
        item[LedgerEscrowFields.LegStatus] = new Dictionary<string, object>
        {
            [LedgerEscrowFields.LegCrop] = cropLeg,
            [LedgerEscrowFields.LegCommission] = cropLeg
        };
        item["deliveryConfirmedAt"] = "2020-01-01T00:00:00Z";
        item["expiresAt"] = "2020-01-02T00:00:00Z";

        Assert.Equal(expected, EscrowService.MapToEscrowDto(item).RefundPending);
        Assert.Equal(expected, EscrowService.MapToEscrowSummaryDto(item, isBuyer: true).RefundPending);
    }

    [Fact]
    public async Task GetHistoryAsync_Summary_CarriesFarmerLegAndNoTruckerLegWithoutSplit()
    {
        var items = new List<Dictionary<string, object>> { MakeEscrowItem() };
        _mockEscrowRepo.QueryByFarmerAsync(FarmerId, null, 20, null)
            .Returns((items, (Dictionary<string, AttributeValue>?)null));

        var result = await _service.GetHistoryAsync(FarmerId, null, "farmer", null, null, 20, null);

        var summary = Assert.Single(result.Value!.Escrows);
        Assert.Equal(14_625m, summary.FarmerPayout);
        Assert.Null(summary.TruckerPayout);
        Assert.Null(summary.TruckerId);
        Assert.Equal(summary.Amount, summary.FarmerPayout + summary.Commission);
    }

    // ──────────────────────────────────────────────
    // MapToEscrowDto
    // ──────────────────────────────────────────────

    [Fact]
    public void MapToEscrowDto_BasicMapping_CorrectFields()
    {
        var item = MakeEscrowItem();

        var dto = EscrowService.MapToEscrowDto(item);

        Assert.Equal("escrow-001", dto.EscrowId);
        Assert.Equal(DeliveryId, dto.DeliveryId);
        Assert.Equal(BuyerId, dto.BuyerId);
        Assert.Equal(FarmerId, dto.FarmerId);
        Assert.Equal(15_000m, dto.Amount);
        Assert.Equal(375m, dto.Commission);
        Assert.Equal(0.025m, dto.CommissionRate);
        Assert.Equal(14_625m, dto.FarmerPayout);
        Assert.Equal("ETB", dto.Currency);
        Assert.Equal("escrowed", dto.Status);
        Assert.Null(dto.Dispute);
        Assert.Null(dto.TruckerPayout);
        Assert.Null(dto.TruckerId);
    }

    [Fact]
    public void MapToEscrowDto_WithTruckerSplit_MapsTruckerLeg()
    {
        var item = MakeEscrowItem(amount: 16_000m, commission: 375m, farmerPayout: 14_625m);
        item["truckerId"] = "trucker-789";
        item["truckerPayout"] = 1_000m;

        var dto = EscrowService.MapToEscrowDto(item);

        Assert.Equal("trucker-789", dto.TruckerId);
        Assert.Equal(1_000m, dto.TruckerPayout);
        Assert.Equal(dto.Amount, dto.FarmerPayout + dto.TruckerPayout!.Value + dto.Commission);
    }

    [Fact]
    public void MapToEscrowDto_WithDispute_MapsDisputeFields()
    {
        var item = MakeEscrowItem(status: "disputed");
        item["disputeId"] = "dispute-001";
        item["disputedBy"] = BuyerId;
        item["disputeReason"] = "damaged_goods";
        item["disputeDescription"] = "Bags were wet.";
        item["disputeCreatedAt"] = "2026-02-18T14:00:00Z";
        item["disputeEvidenceRefs"] = "photos/damage-1.jpg,photos/damage-2.jpg";

        var dto = EscrowService.MapToEscrowDto(item);

        Assert.NotNull(dto.Dispute);
        Assert.Equal("dispute-001", dto.Dispute!.DisputeId);
        Assert.Equal(BuyerId, dto.Dispute.DisputedBy);
        Assert.Equal("damaged_goods", dto.Dispute.Reason);
        Assert.Equal("Bags were wet.", dto.Dispute.Description);
        Assert.Equal(2, dto.Dispute.EvidenceRefs!.Count);
    }

    // ──────────────────────────────────────────────
    // Security: M1 — Concurrent idempotency key writes
    // ──────────────────────────────────────────────

    [Fact]
    public async Task InitiateAsync_ConcurrentIdempotencyStore_Returns409()
    {
        // Simulate: StoreAsync returns false (another request already claimed the key)
        _mockIdempotencyRepo.StoreAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string?>())
            .Returns(false);

        var request = MakeInitiateRequest();

        var result = await _service.InitiateAsync(request, BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_003", result.Error!.Code);
        Assert.Equal(409, result.Error.HttpStatus);
    }

    // NOTE: Release/Refund concurrency is now guarded by the settlement lock (see
    // ReleaseAsync_LosesSettlementLock_* tests), not the idempotency StoreAsync — so the
    // old ReleaseAsync/RefundAsync ConcurrentIdempotencyStore tests were removed. Dispute
    // still uses the StoreAsync guard, so its test remains below.

    [Fact]
    public async Task DisputeAsync_ConcurrentIdempotencyStore_Returns409()
    {
        var escrowItem = MakeEscrowItem(status: "escrowed");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        _mockIdempotencyRepo.StoreAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string?>())
            .Returns(false);

        var request = new DisputeEscrowRequest
        {
            EscrowId = "escrow-001",
            DisputedBy = BuyerId,
            Reason = "damaged_goods",
            IdempotencyKey = $"{BuyerId}:escrow-001:dispute:1708171200000"
        };

        var result = await _service.DisputeAsync(request, BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_003", result.Error!.Code);
        Assert.Equal(409, result.Error.HttpStatus);
    }

    // ──────────────────────────────────────────────
    // Security: M2 — Authorization checks on release/refund
    // ──────────────────────────────────────────────

    [Fact]
    public async Task ReleaseAsync_RegularUser_Returns403()
    {
        var request = new ReleaseEscrowRequest
        {
            EscrowId = "escrow-001",
            Trigger = "delivery_confirmed",
            DeliveryId = DeliveryId,
            IdempotencyKey = $"{BuyerId}:escrow-001:release:1708171200000"
        };

        var result = await _service.ReleaseAsync(request, BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_015", result.Error!.Code);
        Assert.Equal(403, result.Error.HttpStatus);
    }

    [Fact]
    public async Task ReleaseAsync_AsAdmin_Succeeds()
    {
        var escrowItem = MakeEscrowItem(status: "escrowed");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        var mockUserRepo = Substitute.For<IUserRepository>();
        mockUserRepo.GetUserByIdAsync("admin-user").Returns(MakeAdminUser("admin-user"));
        mockUserRepo.GetUserByIdAsync(FarmerId).Returns(MakeVerifiedUser(FarmerId, "farmer"));
        mockUserRepo.GetUserByIdAsync(BuyerId).Returns(MakeVerifiedUser(BuyerId, "buyer"));
        var service = CreateServiceWithUserRepo(mockUserRepo);

        var request = new ReleaseEscrowRequest
        {
            EscrowId = "escrow-001",
            Trigger = "admin_override",
            DeliveryId = DeliveryId,
            IdempotencyKey = $"admin:escrow-001:release:1708171200000"
        };

        var result = await service.ReleaseAsync(request, "admin-user", role: "admin");

        Assert.True(result.IsSuccess);
    }

    [Fact]
    public async Task RefundAsync_RegularUser_Returns403()
    {
        var request = new RefundEscrowRequest
        {
            EscrowId = "escrow-001",
            Trigger = "delivery_timeout",
            IdempotencyKey = $"{BuyerId}:escrow-001:refund:1708257600000"
        };

        var result = await _service.RefundAsync(request, BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_021", result.Error!.Code);
        Assert.Equal(403, result.Error.HttpStatus);
    }

    [Fact]
    public async Task RefundAsync_FarmerCannotRefund_Returns403()
    {
        var request = new RefundEscrowRequest
        {
            EscrowId = "escrow-001",
            Trigger = "delivery_timeout",
            IdempotencyKey = $"{FarmerId}:escrow-001:refund:1708257600000"
        };

        var result = await _service.RefundAsync(request, FarmerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_021", result.Error!.Code);
        Assert.Equal(403, result.Error.HttpStatus);
    }

    [Fact]
    public async Task ReleaseAsync_JwtAdminButDbFarmer_Returns403()
    {
        var mockUserRepo = Substitute.For<IUserRepository>();
        mockUserRepo.GetUserByIdAsync("fake-admin").Returns(new UserDto
        {
            UserId = "fake-admin",
            PhoneNumber = "+251900000001",
            Role = "Farmer",
            Woreda = "test-woreda",
            IsPhoneVerified = true,
            CreatedAt = "2026-02-17T10:00:00.0000000Z",
            UpdatedAt = "2026-02-17T10:00:00.0000000Z",
            Version = 1
        });
        var service = CreateServiceWithUserRepo(mockUserRepo);

        var request = new ReleaseEscrowRequest
        {
            EscrowId = "escrow-001",
            Trigger = "admin_override",
            DeliveryId = DeliveryId,
            IdempotencyKey = $"fake-admin:escrow-001:release:1708171200000"
        };

        var result = await service.ReleaseAsync(request, "fake-admin", role: "admin");

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_015", result.Error!.Code);
        Assert.Equal(403, result.Error.HttpStatus);
    }

    [Fact]
    public async Task ReleaseAsync_JwtAdminButUserNotFound_Returns403()
    {
        var mockUserRepo = Substitute.For<IUserRepository>();
        mockUserRepo.GetUserByIdAsync("ghost-admin").Returns((UserDto?)null);
        var service = CreateServiceWithUserRepo(mockUserRepo);

        var request = new ReleaseEscrowRequest
        {
            EscrowId = "escrow-001",
            Trigger = "admin_override",
            DeliveryId = DeliveryId,
            IdempotencyKey = $"ghost-admin:escrow-001:release:1708171200000"
        };

        var result = await service.ReleaseAsync(request, "ghost-admin", role: "admin");

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_015", result.Error!.Code);
        Assert.Equal(403, result.Error.HttpStatus);
    }

    [Fact]
    public async Task ReleaseAsync_NoUserRepoInjected_AdminReturns403()
    {
        // A service with no IUserRepository (null) must fail-closed on admin verification.
        var noRepoService = new EscrowService(
            _mockEscrowRepo, _mockAuditRepo, _mockIdempotencyRepo, _mockTelebirrGateway);
        var request = new ReleaseEscrowRequest
        {
            EscrowId = "escrow-001",
            Trigger = "admin_override",
            DeliveryId = DeliveryId,
            IdempotencyKey = $"admin:escrow-001:release:1708171200000"
        };

        var result = await noRepoService.ReleaseAsync(request, "admin-user", role: "admin");

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_015", result.Error!.Code);
        Assert.Equal(403, result.Error.HttpStatus);
    }

    // ──────────────────────────────────────────────
    // Security: M4 — Fayda ID enforcement for high-value transactions
    // ──────────────────────────────────────────────

    [Fact]
    public async Task InitiateAsync_HighValueWithoutBuyerFaydaId_Returns403()
    {
        var mockUserRepo = Substitute.For<IUserRepository>();
        mockUserRepo.GetUserByIdAsync(BuyerId).Returns(new UserDto
        {
            UserId = BuyerId,
            PhoneNumber = "+251912345678",
            Role = "Buyer",
            Woreda = "test-woreda",
            FaydaVerified = false, // Not Fayda-verified
            IsPhoneVerified = true,
            CreatedAt = "2026-01-01T00:00:00Z",
            UpdatedAt = "2026-01-01T00:00:00Z",
            Version = 1
        });
        mockUserRepo.GetUserByIdAsync(FarmerId).Returns(new UserDto
        {
            UserId = FarmerId,
            PhoneNumber = "+251922222222",
            Role = "Farmer",
            Woreda = "test-woreda",
            FaydaVerified = true,
            FaydaId = "FAYDA-FARMER-001",
            IsPhoneVerified = true,
            CreatedAt = "2026-01-01T00:00:00Z",
            UpdatedAt = "2026-01-01T00:00:00Z",
            Version = 1
        });

        var serviceWithUserRepo = CreateServiceWithUserRepo(mockUserRepo);
        var request = MakeInitiateRequest(amount: 15_000m); // Above 10,000 threshold

        var result = await serviceWithUserRepo.InitiateAsync(request, BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_007", result.Error!.Code);
        Assert.Equal(403, result.Error.HttpStatus);
        Assert.Contains("Buyer", result.Error.Message);
    }

    [Fact]
    public async Task InitiateAsync_HighValueWithoutFarmerFaydaId_Returns403()
    {
        var mockUserRepo = Substitute.For<IUserRepository>();
        mockUserRepo.GetUserByIdAsync(BuyerId).Returns(new UserDto
        {
            UserId = BuyerId,
            PhoneNumber = "+251912345678",
            Role = "Buyer",
            Woreda = "test-woreda",
            FaydaVerified = true,
            FaydaId = "FAYDA-BUYER-001",
            IsPhoneVerified = true,
            CreatedAt = "2026-01-01T00:00:00Z",
            UpdatedAt = "2026-01-01T00:00:00Z",
            Version = 1
        });
        mockUserRepo.GetUserByIdAsync(FarmerId).Returns(new UserDto
        {
            UserId = FarmerId,
            PhoneNumber = "+251922222222",
            Role = "Farmer",
            Woreda = "test-woreda",
            FaydaVerified = false, // Not Fayda-verified
            IsPhoneVerified = true,
            CreatedAt = "2026-01-01T00:00:00Z",
            UpdatedAt = "2026-01-01T00:00:00Z",
            Version = 1
        });

        var serviceWithUserRepo = CreateServiceWithUserRepo(mockUserRepo);
        var request = MakeInitiateRequest(amount: 15_000m);

        var result = await serviceWithUserRepo.InitiateAsync(request, BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_007", result.Error!.Code);
        Assert.Equal(403, result.Error.HttpStatus);
        Assert.Contains("Farmer", result.Error.Message);
    }

    [Fact]
    public async Task InitiateAsync_HighValueWithBothFaydaIds_Succeeds()
    {
        var mockUserRepo = Substitute.For<IUserRepository>();
        mockUserRepo.GetUserByIdAsync(BuyerId).Returns(new UserDto
        {
            UserId = BuyerId,
            PhoneNumber = "+251912345678",
            Role = "Buyer",
            Woreda = "test-woreda",
            FaydaVerified = true,
            FaydaId = "FAYDA-BUYER-001",
            IsPhoneVerified = true,
            CreatedAt = "2026-01-01T00:00:00Z",
            UpdatedAt = "2026-01-01T00:00:00Z",
            Version = 1
        });
        mockUserRepo.GetUserByIdAsync(FarmerId).Returns(new UserDto
        {
            UserId = FarmerId,
            PhoneNumber = "+251922222222",
            Role = "Farmer",
            Woreda = "test-woreda",
            FaydaVerified = true,
            FaydaId = "FAYDA-FARMER-001",
            IsPhoneVerified = true,
            CreatedAt = "2026-01-01T00:00:00Z",
            UpdatedAt = "2026-01-01T00:00:00Z",
            Version = 1
        });

        var serviceWithUserRepo = CreateServiceWithUserRepo(mockUserRepo);
        var request = MakeInitiateRequest(amount: 15_000m);

        var result = await serviceWithUserRepo.InitiateAsync(request, BuyerId);

        Assert.True(result.IsSuccess);
        Assert.Equal("escrowed", result.Value!.Status);
    }

    [Fact]
    public async Task InitiateAsync_BelowFaydaThreshold_DoesNotRequireFayda()
    {
        // Below the 10,000 ETB threshold, an unverified (non-Fayda) buyer is still allowed.
        var mockUserRepo = Substitute.For<IUserRepository>();
        mockUserRepo.GetUserByIdAsync(BuyerId).Returns(MakeUnverifiedFaydaUser(BuyerId, "buyer"));
        mockUserRepo.GetUserByIdAsync(FarmerId).Returns(MakeVerifiedUser(FarmerId, "farmer"));

        var serviceWithUserRepo = CreateServiceWithUserRepo(mockUserRepo);
        var request = MakeInitiateRequest(amount: 5_000m); // Below 10,000 threshold

        var result = await serviceWithUserRepo.InitiateAsync(request, BuyerId);

        Assert.True(result.IsSuccess);
    }

    [Fact]
    public async Task InitiateAsync_ExactFaydaThreshold_DoesNotRequireFayda()
    {
        // amount == 10,000 should NOT trigger Fayda check (it's > 10,000, not >=)
        var mockUserRepo = Substitute.For<IUserRepository>();
        mockUserRepo.GetUserByIdAsync(BuyerId).Returns(MakeUnverifiedFaydaUser(BuyerId, "buyer"));
        mockUserRepo.GetUserByIdAsync(FarmerId).Returns(MakeVerifiedUser(FarmerId, "farmer"));

        var serviceWithUserRepo = CreateServiceWithUserRepo(mockUserRepo);
        var request = MakeInitiateRequest(amount: 10_000m);

        var result = await serviceWithUserRepo.InitiateAsync(request, BuyerId);

        Assert.True(result.IsSuccess);
    }

    // ──────────────────────────────────────────────
    // Security: S3 — Number formatting is locale-invariant
    // ──────────────────────────────────────────────

    [Theory]
    [InlineData(1.5)]
    [InlineData(0.001)]
    [InlineData(1234.56)]
    public void ToAttributeValue_DecimalValues_UseInvariantCulture(double value)
    {
        var decimalValue = (decimal)value;
        var result = CropRepository.ToAttributeValue(decimalValue);

        Assert.NotNull(result.N);
        // Must use '.' as decimal separator regardless of culture
        Assert.DoesNotContain(",", result.N);
        Assert.Equal(decimalValue.ToString(CultureInfo.InvariantCulture), result.N);
    }

    [Theory]
    [InlineData(1.5)]
    [InlineData(0.001)]
    [InlineData(1234.56)]
    public void ToAttributeValue_DoubleValues_UseInvariantCulture(double value)
    {
        var result = CropRepository.ToAttributeValue(value);

        Assert.NotNull(result.N);
        Assert.DoesNotContain(",", result.N);
        Assert.Equal(value.ToString(CultureInfo.InvariantCulture), result.N);
    }

    [Theory]
    [InlineData(42)]
    [InlineData(-100)]
    [InlineData(0)]
    public void ToAttributeValue_IntValues_UseInvariantCulture(int value)
    {
        var result = CropRepository.ToAttributeValue(value);

        Assert.NotNull(result.N);
        Assert.Equal(value.ToString(CultureInfo.InvariantCulture), result.N);
    }

    [Theory]
    [InlineData(9999999999L)]
    [InlineData(-1L)]
    public void ToAttributeValue_LongValues_UseInvariantCulture(long value)
    {
        var result = CropRepository.ToAttributeValue(value);

        Assert.NotNull(result.N);
        Assert.Equal(value.ToString(CultureInfo.InvariantCulture), result.N);
    }

    // ──────────────────────────────────────────────
    // Dispute input validation (S2 security fix)
    // ──────────────────────────────────────────────

    [Fact]
    public async Task DisputeAsync_DescriptionTooLong_ReturnsEscrow017()
    {
        var escrowItem = MakeEscrowItem(status: "escrowed");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        var request = new DisputeEscrowRequest
        {
            EscrowId = "escrow-001",
            DisputedBy = BuyerId,
            Reason = "damaged_goods",
            Description = new string('A', 1001), // Exceeds 1000 char limit
            IdempotencyKey = $"{BuyerId}:escrow-001:dispute:1708171200000"
        };

        var result = await _service.DisputeAsync(request, BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_017", result.Error!.Code);
        Assert.Equal(400, result.Error.HttpStatus);
        Assert.Equal("description", result.Error.Field);
    }

    [Fact]
    public async Task DisputeAsync_Description1000Chars_Succeeds()
    {
        var escrowItem = MakeEscrowItem(status: "escrowed");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        var request = new DisputeEscrowRequest
        {
            EscrowId = "escrow-001",
            DisputedBy = BuyerId,
            Reason = "damaged_goods",
            Description = new string('A', 1000), // Exactly 1000 — allowed
            IdempotencyKey = $"{BuyerId}:escrow-001:dispute:1708171200000"
        };

        var result = await _service.DisputeAsync(request, BuyerId);

        Assert.True(result.IsSuccess);
    }

    [Fact]
    public async Task DisputeAsync_TooManyEvidenceRefs_ReturnsEscrow017()
    {
        var escrowItem = MakeEscrowItem(status: "escrowed");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        var request = new DisputeEscrowRequest
        {
            EscrowId = "escrow-001",
            DisputedBy = BuyerId,
            Reason = "damaged_goods",
            EvidenceRefs = new List<string> { "a", "b", "c", "d", "e", "f" }, // 6 > max 5
            IdempotencyKey = $"{BuyerId}:escrow-001:dispute:1708171200000"
        };

        var result = await _service.DisputeAsync(request, BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_017", result.Error!.Code);
        Assert.Equal("evidenceRefs", result.Error.Field);
    }

    [Fact]
    public async Task DisputeAsync_EvidenceRefTooLong_ReturnsEscrow017()
    {
        var escrowItem = MakeEscrowItem(status: "escrowed");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        var request = new DisputeEscrowRequest
        {
            EscrowId = "escrow-001",
            DisputedBy = BuyerId,
            Reason = "damaged_goods",
            EvidenceRefs = new List<string> { new string('X', 201) }, // Exceeds 200 char limit
            IdempotencyKey = $"{BuyerId}:escrow-001:dispute:1708171200000"
        };

        var result = await _service.DisputeAsync(request, BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_017", result.Error!.Code);
        Assert.Equal("evidenceRefs", result.Error.Field);
    }

    [Fact]
    public async Task DisputeAsync_EmptyEvidenceRef_ReturnsEscrow017()
    {
        var escrowItem = MakeEscrowItem(status: "escrowed");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        var request = new DisputeEscrowRequest
        {
            EscrowId = "escrow-001",
            DisputedBy = BuyerId,
            Reason = "damaged_goods",
            EvidenceRefs = new List<string> { "valid-ref.jpg", "" }, // Empty ref not allowed
            IdempotencyKey = $"{BuyerId}:escrow-001:dispute:1708171200000"
        };

        var result = await _service.DisputeAsync(request, BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_017", result.Error!.Code);
        Assert.Equal("evidenceRefs", result.Error.Field);
    }

    [Fact]
    public async Task DisputeAsync_ValidEvidenceRefs_Succeeds()
    {
        var escrowItem = MakeEscrowItem(status: "escrowed");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        var request = new DisputeEscrowRequest
        {
            EscrowId = "escrow-001",
            DisputedBy = BuyerId,
            Reason = "damaged_goods",
            EvidenceRefs = new List<string> { "photo1.jpg", "photo2.jpg", "photo3.jpg" },
            IdempotencyKey = $"{BuyerId}:escrow-001:dispute:1708171200000"
        };

        var result = await _service.DisputeAsync(request, BuyerId);

        Assert.True(result.IsSuccess);
    }

    // ──────────────────────────────────────────────
    // Dispute from "released" state — invalid
    // ──────────────────────────────────────────────

    [Fact]
    public async Task DisputeAsync_FromReleasedState_ReturnsInvalidTransition()
    {
        var escrowItem = MakeEscrowItem(status: "released");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        var request = new DisputeEscrowRequest
        {
            EscrowId = "escrow-001",
            DisputedBy = BuyerId,
            Reason = "damaged_goods",
            IdempotencyKey = $"{BuyerId}:escrow-001:dispute:1708171200000"
        };

        var result = await _service.DisputeAsync(request, BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_INVALID_TRANSITION", result.Error!.Code);
        Assert.Equal(422, result.Error.HttpStatus);
        Assert.Equal("Cannot dispute escrow in 'released' state. Must be 'escrowed'.", result.Error.Message);
    }

    [Theory]
    [InlineData("held", "This payment is under review, so it cannot be disputed now.")]
    [InlineData("dispute_resolved", "The dispute on this payment is already decided, so it cannot be disputed again.")]
    public async Task DisputeAsync_StatusOldAppsAreShownAsAnother_NamesNoStatus(string status, string message)
    {
        // FUP-108: apps before build 2 are shown held as escrowed and dispute_resolved as disputed (FUP-61),
        // so the refusal gives the reason in words and names no stored status, for every app.
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(MakeEscrowItem(status: status));

        var result = await _service.DisputeAsync(new DisputeEscrowRequest
        {
            EscrowId = "escrow-001",
            DisputedBy = BuyerId,
            Reason = "damaged_goods",
            IdempotencyKey = $"{BuyerId}:escrow-001:dispute:1708171200000"
        }, BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_INVALID_TRANSITION", result.Error!.Code);
        Assert.Equal(422, result.Error.HttpStatus);
        Assert.Equal(message, result.Error.Message);
        Assert.Equal(message, EscrowService.DisputeRaceRefusal(MakeEscrowItem(status: status)).Error!.Message);
    }

    // ──────────────────────────────────────────────
    // Release from "released" state — invalid
    // ──────────────────────────────────────────────

    [Fact]
    public async Task ReleaseAsync_FromReleasedState_ReturnsInvalidTransition()
    {
        var escrowItem = MakeEscrowItem(status: "released");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        var request = new ReleaseEscrowRequest
        {
            EscrowId = "escrow-001",
            Trigger = "delivery_confirmed",
            DeliveryId = DeliveryId,
            IdempotencyKey = $"system:escrow-001:release:1708171200000"
        };

        var result = await _service.ReleaseAsync(request, "system");

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_INVALID_TRANSITION", result.Error!.Code);
        Assert.Equal(422, result.Error.HttpStatus);
    }

    // ──────────────────────────────────────────────
    // Commission edge case: 200 ETB → 5 ETB min
    // ──────────────────────────────────────────────

    [Fact]
    public async Task InitiateAsync_CommissionEdge_200ETB_MinCommission()
    {
        // 200 * 0.025 = 5.0 — exactly at the minimum, should be 5 ETB
        var request = MakeInitiateRequest(amount: 200m);

        var result = await _service.InitiateAsync(request, BuyerId);

        Assert.True(result.IsSuccess);
        Assert.Equal(5.0m, result.Value!.Commission);
        Assert.Equal(195.0m, result.Value.FarmerPayout);
    }

    // ──────────────────────────────────────────────
    // Amount boundary tests
    // ──────────────────────────────────────────────

    [Fact]
    public async Task InitiateAsync_Amount99ETB_ReturnsEscrow001()
    {
        var request = MakeInitiateRequest(amount: 99m);

        var result = await _service.InitiateAsync(request, BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_001", result.Error!.Code);
    }

    [Fact]
    public async Task InitiateAsync_Amount500001ETB_ReturnsEscrow001()
    {
        var request = MakeInitiateRequest(amount: 500_001m);

        var result = await _service.InitiateAsync(request, BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_001", result.Error!.Code);
    }

    [Fact]
    public async Task InitiateAsync_Amount100ETB_Succeeds()
    {
        var request = MakeInitiateRequest(amount: 100m);

        var result = await _service.InitiateAsync(request, BuyerId);

        Assert.True(result.IsSuccess);
    }

    [Fact]
    public async Task InitiateAsync_Amount500000ETB_Succeeds()
    {
        // High-value txn with a fully verified buyer + farmer (default _service user repo).
        var request = MakeInitiateRequest(amount: 500_000m);

        var result = await _service.InitiateAsync(request, BuyerId);

        Assert.True(result.IsSuccess);
    }

    [Fact]
    public async Task InitiateAsync_HighValue_NoUserRepo_FailsClosed()
    {
        // Fayda is mandatory above 10,000 ETB. With no verification source available, the
        // service MUST fail closed rather than silently skip the regulatory check (B4/A6).
        var noRepoService = new EscrowService(
            _mockEscrowRepo, _mockAuditRepo, _mockIdempotencyRepo, _mockTelebirrGateway);
        var request = MakeInitiateRequest(amount: 500_000m);

        var result = await noRepoService.InitiateAsync(request, BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_007", result.Error!.Code);
        Assert.Equal(403, result.Error.HttpStatus);
    }

    // ──────────────────────────────────────────────
    // Review fixes: duplicate-delivery, precision, rounding, delivery/farmer
    // validation, order-split reconciliation, triggers, concurrency
    // ──────────────────────────────────────────────

    private EscrowService CreateServiceWithDeliveryRepo(IDeliveryRepository deliveryRepo)
        => new(_mockEscrowRepo, _mockAuditRepo, _mockIdempotencyRepo, _mockTelebirrGateway,
            _mockUserRepo, null, deliveryRepo);

    private EscrowService CreateServiceWithOrderRepo(IOrderRepository orderRepo)
        => new(_mockEscrowRepo, _mockAuditRepo, _mockIdempotencyRepo, _mockTelebirrGateway,
            _mockUserRepo, orderRepo);

    private EscrowService CreateServiceWithDeliveryAndOrderRepo(
        IDeliveryRepository deliveryRepo, IOrderRepository orderRepo)
        => new(_mockEscrowRepo, _mockAuditRepo, _mockIdempotencyRepo, _mockTelebirrGateway,
            _mockUserRepo, orderRepo, deliveryRepo);

    /// <summary>A pending delivery whose parties are the standard test buyer and farmer.</summary>
    private static Dictionary<string, object> MakeBoundDelivery(
        string buyerId = BuyerId, string farmerId = FarmerId, string? orderId = null)
    {
        var delivery = new Dictionary<string, object>
        {
            { "buyerId", buyerId }, { "farmerId", farmerId }, { "status", "pending" }
        };
        if (orderId != null)
        {
            delivery["orderId"] = orderId;
        }

        return delivery;
    }

    /// <summary>An order whose split (11,500 + 3,000 + 500) reconciles to a 15,000 ETB total.</summary>
    private static Dictionary<string, object> MakeBoundOrder(
        string buyerId = BuyerId, decimal orderTotal = 15_000m) => new()
    {
        { "buyerId", buyerId }, { "deliveryId", DeliveryId }, { "orderTotal", orderTotal },
        { "cropCost", 11_500m }, { "transportCost", 3_000m },
        { "commissionAmount", 500m }, { "truckerId", "trucker-1" }
    };

    [Fact]
    public async Task InitiateAsync_ActiveEscrowExistsForDelivery_ReturnsEscrow009()
    {
        _mockEscrowRepo.GetByDeliveryIdAsync(DeliveryId).Returns(new Dictionary<string, object>
        {
            { "escrowId", "escrow-existing" }, { "status", "escrowed" }
        });

        var result = await _service.InitiateAsync(MakeInitiateRequest(), BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_009", result.Error!.Code);
        Assert.Equal(409, result.Error.HttpStatus);
    }

    [Fact]
    public async Task InitiateAsync_OrderFundedEscrowLinkedToDelivery_ReturnsEscrow024NotEscrow009()
    {
        // SIM-24: the buyer paid at order time; delivery linkage stamped the deliveryId
        // on the order-funded record, so the per-delivery lookup finds it first. The
        // double-charge code must win over the duplicate-delivery code.
        _mockEscrowRepo.GetByDeliveryIdAsync(DeliveryId).Returns(new Dictionary<string, object>
        {
            { "escrowId", "escrow-order-order-001" }, { "orderId", "order-001" },
            { "deliveryId", DeliveryId }, { "status", "escrowed" }, { "source", "order" }
        });

        var result = await _service.InitiateAsync(MakeInitiateRequest(), BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_024", result.Error!.Code);
        Assert.Equal(409, result.Error.HttpStatus);
        Assert.Equal("orderId", result.Error.Field);
    }

    [Fact]
    public async Task InitiateAsync_OrderFundedEscrowWithoutSourceAttr_ReturnsEscrow024ByDeterministicId()
    {
        // Older order-funded rows are still recognised by their deterministic id.
        _mockEscrowRepo.GetByDeliveryIdAsync(DeliveryId).Returns(new Dictionary<string, object>
        {
            { "escrowId", "escrow-order-order-001" }, { "orderId", "order-001" }, { "status", "escrowed" }
        });

        var result = await _service.InitiateAsync(MakeInitiateRequest(), BuyerId);

        Assert.Equal("ESCROW_024", result.Error!.Code);
    }

    [Fact]
    public async Task InitiateAsync_DeliveryEscrowCarryingOrderId_StillReturnsEscrow009()
    {
        // A second delivery-initiated escrow (source=delivery) is a duplicate for the
        // delivery, not a double charge of the order.
        _mockEscrowRepo.GetByDeliveryIdAsync(DeliveryId).Returns(new Dictionary<string, object>
        {
            { "escrowId", "escrow-existing" }, { "orderId", "order-001" },
            { "status", "escrowed" }, { "source", "delivery" }
        });

        var result = await _service.InitiateAsync(MakeInitiateRequest(), BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_009", result.Error!.Code);
        Assert.Equal("deliveryId", result.Error.Field);
    }

    [Fact]
    public async Task InitiateAsync_RefundedOrderFundedEscrowOnDelivery_DoesNotBlock()
    {
        // An inert (refunded) order-funded record must not raise either 409.
        _mockEscrowRepo.GetByDeliveryIdAsync(DeliveryId).Returns(new Dictionary<string, object>
        {
            { "escrowId", "escrow-order-order-001" }, { "status", "refunded" }, { "source", "order" }
        });

        var result = await _service.InitiateAsync(MakeInitiateRequest(), BuyerId);

        Assert.NotEqual("ESCROW_024", result.Error?.Code);
        Assert.NotEqual("ESCROW_009", result.Error?.Code);
    }

    [Fact]
    public async Task InitiateAsync_DuplicateKeyForAnotherBuyersEscrow_Returns403()
    {
        // Attacker presents a victim's idempotency key; the cached escrow belongs to a
        // different buyer and must NOT be disclosed (A01 IDOR).
        _mockIdempotencyRepo.GetAsync(Arg.Any<string>()).Returns(new Dictionary<string, object>
        {
            { "escrowId", "escrow-victim" }, { "status", "completed" }
        });
        _mockEscrowRepo.GetByIdAsync("escrow-victim")
            .Returns(MakeEscrowItem(escrowId: "escrow-victim", buyerId: "victim-buyer"));

        var result = await _service.InitiateAsync(MakeInitiateRequest(), BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_006", result.Error!.Code);
        Assert.Equal(403, result.Error.HttpStatus);
    }

    [Fact]
    public async Task InitiateAsync_DuplicateKeyForOwnEscrow_ReturnsCached()
    {
        // A genuine same-buyer retry still returns the cached escrow.
        _mockIdempotencyRepo.GetAsync(Arg.Any<string>()).Returns(new Dictionary<string, object>
        {
            { "escrowId", "escrow-own" }, { "status", "completed" }
        });
        _mockEscrowRepo.GetByIdAsync("escrow-own")
            .Returns(MakeEscrowItem(escrowId: "escrow-own", buyerId: BuyerId));

        var result = await _service.InitiateAsync(MakeInitiateRequest(), BuyerId);

        Assert.True(result.IsSuccess);
        Assert.True(result.Value!.IsDuplicate);
    }

    [Fact]
    public async Task InitiateAsync_AmountWithThreeDecimals_ReturnsEscrow001()
    {
        var result = await _service.InitiateAsync(MakeInitiateRequest(amount: 100.999m), BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_001", result.Error!.Code);
    }

    [Fact]
    public async Task InitiateAsync_OddAmount_RoundsCommissionToSantim()
    {
        // 10,001 * 0.025 = 250.025 → rounds away-from-zero to 250.03 (santim precision).
        var result = await _service.InitiateAsync(MakeInitiateRequest(amount: 10_001m), BuyerId);

        Assert.True(result.IsSuccess);
        Assert.Equal(250.03m, result.Value!.Commission);
        Assert.Equal(10_001m - 250.03m, result.Value.FarmerPayout);
    }

    [Fact]
    public async Task InitiateAsync_DeliveryNotFound_ReturnsEscrow008()
    {
        var deliveryRepo = Substitute.For<IDeliveryRepository>();
        deliveryRepo.GetByIdAsync(DeliveryId).Returns((Dictionary<string, object>?)null);

        var result = await CreateServiceWithDeliveryRepo(deliveryRepo)
            .InitiateAsync(MakeInitiateRequest(), BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_008", result.Error!.Code);
        Assert.Equal(404, result.Error.HttpStatus);
    }

    [Fact]
    public async Task InitiateAsync_DeliveryWrongState_ReturnsEscrow010()
    {
        var deliveryRepo = Substitute.For<IDeliveryRepository>();
        deliveryRepo.GetByIdAsync(DeliveryId).Returns(new Dictionary<string, object>
        {
            { "buyerId", BuyerId }, { "farmerId", FarmerId }, { "status", "delivered" }
        });

        var result = await CreateServiceWithDeliveryRepo(deliveryRepo)
            .InitiateAsync(MakeInitiateRequest(), BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_010", result.Error!.Code);
        Assert.Equal(422, result.Error.HttpStatus);
    }

    [Fact]
    public async Task InitiateAsync_DeliveryPending_Succeeds()
    {
        var deliveryRepo = Substitute.For<IDeliveryRepository>();
        deliveryRepo.GetByIdAsync(DeliveryId).Returns(MakeBoundDelivery());

        var result = await CreateServiceWithDeliveryRepo(deliveryRepo)
            .InitiateAsync(MakeInitiateRequest(), BuyerId);

        Assert.True(result.IsSuccess);
    }

    [Fact]
    public async Task InitiateAsync_CallerNotDeliveryBuyer_Returns403Escrow026()
    {
        // SIM-04: a stranger (or the farmer/trucker) holding money against someone
        // else's delivery used to succeed and then block the real buyer (ESCROW_009).
        var deliveryRepo = Substitute.For<IDeliveryRepository>();
        deliveryRepo.GetByIdAsync(DeliveryId).Returns(MakeBoundDelivery(buyerId: "buyer-other"));

        var result = await CreateServiceWithDeliveryRepo(deliveryRepo)
            .InitiateAsync(MakeInitiateRequest(), BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_026", result.Error!.Code);
        Assert.Equal(403, result.Error.HttpStatus);
        await _mockTelebirrGateway.DidNotReceive().HoldFundsAsync(Arg.Any<HoldFundsRequest>());
    }

    [Fact]
    public async Task InitiateAsync_FarmerIdNotDeliveryFarmer_Returns400Escrow027()
    {
        var deliveryRepo = Substitute.For<IDeliveryRepository>();
        deliveryRepo.GetByIdAsync(DeliveryId).Returns(MakeBoundDelivery(farmerId: "farmer-other"));

        var result = await CreateServiceWithDeliveryRepo(deliveryRepo)
            .InitiateAsync(MakeInitiateRequest(), BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_027", result.Error!.Code);
        Assert.Equal(400, result.Error.HttpStatus);
        await _mockTelebirrGateway.DidNotReceive().HoldFundsAsync(Arg.Any<HoldFundsRequest>());
    }

    [Fact]
    public async Task InitiateAsync_AmountDiffersFromOrderTotal_Returns400Escrow028()
    {
        var deliveryRepo = Substitute.For<IDeliveryRepository>();
        deliveryRepo.GetByIdAsync(DeliveryId).Returns(MakeBoundDelivery(orderId: "order-1"));
        var orderRepo = Substitute.For<IOrderRepository>();
        orderRepo.GetByIdAsync("order-1").Returns(MakeBoundOrder(orderTotal: 1_128.74m));

        var result = await CreateServiceWithDeliveryAndOrderRepo(deliveryRepo, orderRepo)
            .InitiateAsync(MakeInitiateRequest(amount: 15_000m), BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_028", result.Error!.Code);
        Assert.Equal(400, result.Error.HttpStatus);
        await _mockTelebirrGateway.DidNotReceive().HoldFundsAsync(Arg.Any<HoldFundsRequest>());
    }

    [Theory]
    [InlineData("funded", null)]
    [InlineData("accepted", null)]
    [InlineData("cancelled", "TB-PAID-1")]
    public async Task InitiateAsync_LinkedOrderAlreadyPaid_Returns409Escrow024(string status, string? telebirrPaymentOrderId)
    {
        // ESC-01: the order's own state says the money is held even when its escrow record is
        // missing (the funding-time create and the delivery-link self-heal both failed).
        var deliveryRepo = Substitute.For<IDeliveryRepository>();
        deliveryRepo.GetByIdAsync(DeliveryId).Returns(MakeBoundDelivery(orderId: "order-1"));
        var order = MakeBoundOrder();
        order["status"] = status;
        if (telebirrPaymentOrderId != null)
        {
            order["telebirrPaymentOrderId"] = telebirrPaymentOrderId;
        }

        var orderRepo = Substitute.For<IOrderRepository>();
        orderRepo.GetByIdAsync("order-1").Returns(order);

        var result = await CreateServiceWithDeliveryAndOrderRepo(deliveryRepo, orderRepo)
            .InitiateAsync(MakeInitiateRequest(), BuyerId);

        Assert.Equal(409, result.Error!.HttpStatus);
        Assert.Equal("ESCROW_024", result.Error.Code);
        await _mockTelebirrGateway.DidNotReceive().HoldFundsAsync(Arg.Any<HoldFundsRequest>());
    }

    [Fact]
    public async Task InitiateAsync_LinkedOrderMissing_Returns422()
    {
        var deliveryRepo = Substitute.For<IDeliveryRepository>();
        deliveryRepo.GetByIdAsync(DeliveryId).Returns(MakeBoundDelivery(orderId: "order-gone"));
        var orderRepo = Substitute.For<IOrderRepository>();
        orderRepo.GetByIdAsync("order-gone").Returns((Dictionary<string, object>?)null);

        var result = await CreateServiceWithDeliveryAndOrderRepo(deliveryRepo, orderRepo)
            .InitiateAsync(MakeInitiateRequest(), BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_VALIDATION", result.Error!.Code);
        Assert.Equal(422, result.Error.HttpStatus);
    }

    [Fact]
    public async Task InitiateAsync_ClientOrderIdDiffersFromDeliveryOrder_Returns400()
    {
        var deliveryRepo = Substitute.For<IDeliveryRepository>();
        deliveryRepo.GetByIdAsync(DeliveryId).Returns(MakeBoundDelivery(orderId: "order-1"));
        var orderRepo = Substitute.For<IOrderRepository>();
        var request = new InitiateEscrowRequest
        {
            DeliveryId = DeliveryId,
            BuyerId = BuyerId,
            FarmerId = FarmerId,
            Amount = 15_000m,
            Currency = "ETB",
            OrderId = "order-2",
            IdempotencyKey = $"{BuyerId}:{DeliveryId}:initiate:1708084800000"
        };

        var result = await CreateServiceWithDeliveryAndOrderRepo(deliveryRepo, orderRepo)
            .InitiateAsync(request, BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_VALIDATION", result.Error!.Code);
        Assert.Equal(400, result.Error.HttpStatus);
        await orderRepo.DidNotReceive().GetByIdAsync(Arg.Any<string>());
    }

    [Fact]
    public async Task InitiateAsync_BoundPartiesAndOrderTotal_SucceedsWithOrderSplit()
    {
        // The legitimate buyer path: parties match, amount == orderTotal, and the payout
        // split comes from the delivery's order even though the client sent no orderId
        // (the mobile client never does).
        var deliveryRepo = Substitute.For<IDeliveryRepository>();
        deliveryRepo.GetByIdAsync(DeliveryId).Returns(MakeBoundDelivery(orderId: "order-1"));
        var orderRepo = Substitute.For<IOrderRepository>();
        orderRepo.GetByIdAsync("order-1").Returns(MakeBoundOrder());

        var result = await CreateServiceWithDeliveryAndOrderRepo(deliveryRepo, orderRepo)
            .InitiateAsync(MakeInitiateRequest(amount: 15_000m), BuyerId);

        Assert.True(result.IsSuccess);
        Assert.Equal(11_500m, result.Value!.FarmerPayout);
        Assert.Equal(500m, result.Value.Commission);
    }

    [Fact]
    public async Task InitiateAsync_RecipientNotFarmer_ReturnsEscrow006()
    {
        var userRepo = Substitute.For<IUserRepository>();
        userRepo.GetUserByIdAsync(BuyerId).Returns(MakeVerifiedUser(BuyerId, "buyer"));
        userRepo.GetUserByIdAsync(FarmerId).Returns(MakeVerifiedUser(FarmerId, "buyer")); // wrong role

        var result = await CreateServiceWithUserRepo(userRepo)
            .InitiateAsync(MakeInitiateRequest(amount: 5_000m), BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_VALIDATION", result.Error!.Code);
    }

    [Fact]
    public async Task InitiateAsync_OrderSplitDoesNotReconcile_ReturnsEscrow001()
    {
        var orderRepo = Substitute.For<IOrderRepository>();
        orderRepo.GetByIdAsync("order-1").Returns(new Dictionary<string, object>
        {
            { "buyerId", BuyerId }, { "deliveryId", DeliveryId }, { "orderTotal", 15_000m },
            { "cropCost", 14_000m }, { "transportCost", 3_000m },
            { "commissionAmount", 500m }, { "truckerId", "trucker-1" }
        });
        // Held amount 15,000 but split sums to 17,500 → must be rejected.
        var request = new InitiateEscrowRequest
        {
            DeliveryId = DeliveryId,
            BuyerId = BuyerId,
            FarmerId = FarmerId,
            Amount = 15_000m,
            Currency = "ETB",
            OrderId = "order-1",
            IdempotencyKey = $"{BuyerId}:{DeliveryId}:initiate:1708084800000"
        };

        var result = await CreateServiceWithOrderRepo(orderRepo).InitiateAsync(request, BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_001", result.Error!.Code);
    }

    [Fact]
    public async Task InitiateAsync_OrderSplitReconciles_Succeeds()
    {
        var orderRepo = Substitute.For<IOrderRepository>();
        orderRepo.GetByIdAsync("order-1").Returns(new Dictionary<string, object>
        {
            { "buyerId", BuyerId }, { "deliveryId", DeliveryId }, { "orderTotal", 15_000m },
            { "cropCost", 11_500m }, { "transportCost", 3_000m },
            { "commissionAmount", 500m }, { "truckerId", "trucker-1" }
        });
        var request = new InitiateEscrowRequest
        {
            DeliveryId = DeliveryId,
            BuyerId = BuyerId,
            FarmerId = FarmerId,
            Amount = 15_000m,
            Currency = "ETB",
            OrderId = "order-1",
            IdempotencyKey = $"{BuyerId}:{DeliveryId}:initiate:1708084800000"
        };

        var result = await CreateServiceWithOrderRepo(orderRepo).InitiateAsync(request, BuyerId);

        Assert.True(result.IsSuccess);
        Assert.Equal(11_500m, result.Value!.FarmerPayout);
    }

    // FUP-129: the stored commissionRate follows the commission actually used.

    private async Task<(EscrowResult<InitiateEscrowResponse> Result, Dictionary<string, object>? Written)>
        InitiateWithOrderAsync(Dictionary<string, object> order)
    {
        Dictionary<string, object>? written = null;
        await _mockEscrowRepo.CreateAsync(Arg.Do<Dictionary<string, object>>(r => written = r));
        var orderRepo = Substitute.For<IOrderRepository>();
        orderRepo.GetByIdAsync("order-1").Returns(order);
        var request = new InitiateEscrowRequest
        {
            DeliveryId = DeliveryId,
            BuyerId = BuyerId,
            FarmerId = FarmerId,
            Amount = 15_000m,
            Currency = "ETB",
            OrderId = "order-1",
            IdempotencyKey = $"{BuyerId}:{DeliveryId}:initiate:1708084800000"
        };

        var result = await CreateServiceWithOrderRepo(orderRepo).InitiateAsync(request, BuyerId);
        return (result, written);
    }

    [Fact]
    public async Task InitiateAsync_OrderSplit_StoresTheOrdersCommissionRate()
    {
        // 10,000 crop at the order's 5 % = 500 commission, plus 4,500 transport.
        var (result, written) = await InitiateWithOrderAsync(new Dictionary<string, object>
        {
            { "buyerId", BuyerId }, { "deliveryId", DeliveryId }, { "orderTotal", 15_000m },
            { "cropCost", 10_000m }, { "transportCost", 4_500m }, { "commissionRate", 0.05 },
            { "commissionAmount", 500m }, { "truckerId", "trucker-1" }
        });

        Assert.True(result.IsSuccess);
        Assert.Equal(0.05m, written!["commissionRate"]);
        Assert.Equal(0.05m, result.Value!.CommissionRate);
        // The money is the order's split, untouched by the rate.
        Assert.Equal(500m, written["commission"]);
        Assert.Equal(10_000m, written["farmerPayout"]);
        Assert.Equal(4_500m, written["truckerPayout"]);
    }

    [Fact]
    public async Task InitiateAsync_OrderSplitWithoutARate_StoresTheRateTheLegsImply()
    {
        // 500 commission on an 11,500 crop leg: 0.0435 to 4 decimals, not 0.025.
        var (result, written) = await InitiateWithOrderAsync(MakeBoundOrder());

        Assert.True(result.IsSuccess);
        Assert.Equal(0.0435m, written!["commissionRate"]);
        Assert.Equal(500m, written["commission"]);
    }

    [Fact]
    public async Task InitiateAsync_OrderWithoutACommissionAmount_StoresTheLegacyRate()
    {
        // The order gives the legs but no commission: the legacy 2.5 % of the amount applies
        // (375 on 15,000), so the legacy rate is stored even though the order carries a rate.
        var (result, written) = await InitiateWithOrderAsync(new Dictionary<string, object>
        {
            { "buyerId", BuyerId }, { "deliveryId", DeliveryId }, { "orderTotal", 15_000m },
            { "cropCost", 11_625m }, { "transportCost", 3_000m }, { "commissionRate", 0.05 },
            { "truckerId", "trucker-1" }
        });

        Assert.True(result.IsSuccess);
        Assert.Equal(375m, written!["commission"]);
        Assert.Equal(0.025m, written["commissionRate"]);
    }

    [Fact]
    public async Task InitiateAsync_NoOrder_StoresTheLegacyRate()
    {
        Dictionary<string, object>? written = null;
        await _mockEscrowRepo.CreateAsync(Arg.Do<Dictionary<string, object>>(r => written = r));

        var result = await _service.InitiateAsync(MakeInitiateRequest(), BuyerId);

        Assert.True(result.IsSuccess);
        Assert.Equal(0.025m, written!["commissionRate"]);
        Assert.Equal(0.025m, result.Value!.CommissionRate);
    }

    [Fact]
    public void MapToEscrowSummaryDto_CarriesTheStoredCommissionRate_NullWhenTheRowHasNone()
    {
        var item = MakeEscrowItem();
        item["commissionRate"] = 0.05m;
        Assert.Equal(0.05m, EscrowService.MapToEscrowSummaryDto(item, isBuyer: true).CommissionRate);

        item.Remove("commissionRate");
        Assert.Null(EscrowService.MapToEscrowSummaryDto(item, isBuyer: true).CommissionRate);
    }

    [Fact]
    public async Task ReleaseAsync_InvalidTrigger_ReturnsValidationError()
    {
        var userRepo = Substitute.For<IUserRepository>();
        userRepo.GetUserByIdAsync("admin-user").Returns(MakeVerifiedUser("admin-user", "admin"));
        userRepo.GetUserByIdAsync(FarmerId).Returns(MakeVerifiedUser(FarmerId, "farmer"));
        var request = new ReleaseEscrowRequest
        {
            EscrowId = "escrow-001",
            Trigger = "bogus",
            DeliveryId = DeliveryId,
            IdempotencyKey = "admin:escrow-001:release:1708171200000"
        };

        var result = await CreateServiceWithUserRepo(userRepo)
            .ReleaseAsync(request, "admin-user", role: "admin");

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_VALIDATION", result.Error!.Code);
    }

    [Fact]
    public async Task ReleaseAsync_LosesSettlementLock_DoesNotCallTelebirr()
    {
        // A concurrent settlement already holds the lock. This release must NOT call Telebirr
        // (no double-payout) and must return a conflict, not a masked success.
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(MakeEscrowItem(status: "escrowed"));
        _mockEscrowRepo
            .TryAcquireSettlementLockAsync("escrow-001", Arg.Any<string>(), "release", Arg.Any<string>())
            .Returns(false);

        var userRepo = Substitute.For<IUserRepository>();
        userRepo.GetUserByIdAsync("admin-user").Returns(MakeVerifiedUser("admin-user", "admin"));
        userRepo.GetUserByIdAsync(FarmerId).Returns(MakeVerifiedUser(FarmerId, "farmer"));
        var request = new ReleaseEscrowRequest
        {
            EscrowId = "escrow-001",
            Trigger = "admin_override",
            DeliveryId = DeliveryId,
            IdempotencyKey = "admin:escrow-001:release:1708171200000"
        };

        var result = await CreateServiceWithUserRepo(userRepo)
            .ReleaseAsync(request, "admin-user", role: "admin");

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_INVALID_TRANSITION", result.Error!.Code);
        await _mockTelebirrGateway.DidNotReceive().ReleaseFundsAsync(Arg.Any<ReleaseFundsRequest>());
    }

    [Fact]
    public async Task RefundAsync_LosesSettlementLockToRelease_DoesNotRefund()
    {
        // Cross-operation race: a release already holds the lock; a concurrent refund must NOT
        // call Telebirr, so funds cannot be released AND refunded from the same hold.
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(MakeEscrowItem(status: "escrowed"));
        _mockEscrowRepo
            .TryAcquireSettlementLockAsync("escrow-001", Arg.Any<string>(), "refund", Arg.Any<string>())
            .Returns(false);

        var userRepo = Substitute.For<IUserRepository>();
        userRepo.GetUserByIdAsync("admin-user").Returns(MakeVerifiedUser("admin-user", "admin"));
        userRepo.GetUserByIdAsync(FarmerId).Returns(MakeVerifiedUser(FarmerId, "farmer"));
        var request = new RefundEscrowRequest
        {
            EscrowId = "escrow-001",
            Trigger = "admin_override",
            IdempotencyKey = "admin:escrow-001:refund:1708171200000"
        };

        var result = await CreateServiceWithUserRepo(userRepo)
            .RefundAsync(request, "admin-user", role: "admin");

        Assert.False(result.IsSuccess);
        await _mockTelebirrGateway.DidNotReceive().RefundFundsAsync(Arg.Any<RefundFundsRequest>());
    }

    [Fact]
    public async Task ReleaseAsync_LockLostButAlreadyReleased_ReturnsDuplicate()
    {
        // Lock unavailable because a prior release already settled it → return the settled result.
        _mockEscrowRepo.GetByIdAsync("escrow-001")
            .Returns(MakeEscrowItem(status: "escrowed"), MakeEscrowItem(status: "completed"));
        _mockEscrowRepo
            .TryAcquireSettlementLockAsync("escrow-001", Arg.Any<string>(), "release", Arg.Any<string>())
            .Returns(false);

        var userRepo = Substitute.For<IUserRepository>();
        userRepo.GetUserByIdAsync("admin-user").Returns(MakeVerifiedUser("admin-user", "admin"));
        userRepo.GetUserByIdAsync(FarmerId).Returns(MakeVerifiedUser(FarmerId, "farmer"));
        var request = new ReleaseEscrowRequest
        {
            EscrowId = "escrow-001",
            Trigger = "admin_override",
            DeliveryId = DeliveryId,
            IdempotencyKey = "admin:escrow-001:release:1708171200000"
        };

        var result = await CreateServiceWithUserRepo(userRepo)
            .ReleaseAsync(request, "admin-user", role: "admin");

        Assert.True(result.IsSuccess);
        await _mockTelebirrGateway.DidNotReceive().ReleaseFundsAsync(Arg.Any<ReleaseFundsRequest>());
    }

    // ──────────────────────────────────────────────
    // Refund not found
    // ──────────────────────────────────────────────

    [Fact]
    public async Task RefundAsync_NotFound_ReturnsEscrow016()
    {
        _mockEscrowRepo.GetByIdAsync("escrow-999").Returns((Dictionary<string, object>?)null);

        var request = new RefundEscrowRequest
        {
            EscrowId = "escrow-999",
            Trigger = "admin_override",
            IdempotencyKey = $"system:escrow-999:refund:1708257600000"
        };

        var result = await _service.RefundAsync(request, "system");

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_016", result.Error!.Code);
        Assert.Equal(404, result.Error.HttpStatus);
    }

    // ──────────────────────────────────────────────
    // Refund duplicate idempotency
    // ──────────────────────────────────────────────

    [Fact]
    public async Task RefundAsync_DuplicateIdempotency_ReturnsCached()
    {
        var escrowItem = MakeEscrowItem(status: "refunded");
        escrowItem["refundedAt"] = "2026-02-18T10:00:00Z";
        escrowItem["telebirrRefundRef"] = "MOCK-REFUND-REF";

        _mockIdempotencyRepo.GetAsync(Arg.Any<string>())
            .Returns(new Dictionary<string, object>
            {
                { "escrowId", "escrow-001" },
                { "status", "completed" }
            });
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        var request = new RefundEscrowRequest
        {
            EscrowId = "escrow-001",
            Trigger = "delivery_timeout",
            IdempotencyKey = $"system:escrow-001:refund:1708257600000"
        };

        var result = await _service.RefundAsync(request, "system");

        Assert.True(result.IsSuccess);
        Assert.True(result.IsDuplicate);
    }

    // ──────────────────────────────────────────────
    // Dispute duplicate idempotency
    // ──────────────────────────────────────────────

    [Fact]
    public async Task DisputeAsync_DuplicateIdempotency_ReturnsCached()
    {
        var escrowItem = MakeEscrowItem(status: "disputed");
        escrowItem["disputeId"] = "dispute-001";
        escrowItem["disputedBy"] = BuyerId;
        escrowItem["disputeReason"] = "damaged_goods";
        escrowItem["disputeCreatedAt"] = "2026-02-18T14:00:00Z";
        escrowItem["disputeWindowEndsAt"] = "2026-02-20T14:00:00Z";

        _mockIdempotencyRepo.GetAsync(Arg.Any<string>())
            .Returns(new Dictionary<string, object>
            {
                { "escrowId", "escrow-001" },
                { "status", "completed" }
            });
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        var request = new DisputeEscrowRequest
        {
            EscrowId = "escrow-001",
            DisputedBy = BuyerId,
            Reason = "damaged_goods",
            IdempotencyKey = $"{BuyerId}:escrow-001:dispute:1708171200000"
        };

        var result = await _service.DisputeAsync(request, BuyerId);

        Assert.True(result.IsSuccess);
        Assert.True(result.IsDuplicate);
    }

    // ──────────────────────────────────────────────
    // Dispute not found
    // ──────────────────────────────────────────────

    [Fact]
    public async Task DisputeAsync_NotFound_ReturnsEscrow016()
    {
        _mockEscrowRepo.GetByIdAsync("escrow-999").Returns((Dictionary<string, object>?)null);

        var request = new DisputeEscrowRequest
        {
            EscrowId = "escrow-999",
            DisputedBy = BuyerId,
            Reason = "damaged_goods",
            IdempotencyKey = $"{BuyerId}:escrow-999:dispute:1708171200000"
        };

        var result = await _service.DisputeAsync(request, BuyerId);

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_016", result.Error!.Code);
        Assert.Equal(404, result.Error.HttpStatus);
    }

    // ──────────────────────────────────────────────
    // Audit trail for Telebirr failures (S1)
    // ──────────────────────────────────────────────

    [Fact]
    public async Task InitiateAsync_TelebirrFailure_CreatesAuditEntry()
    {
        _mockTelebirrGateway.HoldFundsAsync(Arg.Any<HoldFundsRequest>())
            .Returns(new HoldFundsResponse
            {
                Success = false,
                ErrorCode = "TELEBIRR_HOLD_FAILED",
                ErrorMessage = "Insufficient balance."
            });

        var request = MakeInitiateRequest();
        await _service.InitiateAsync(request, BuyerId);

        // initiate audit + hold_failed audit = 2 entries
        await _mockAuditRepo.Received(2).AppendAsync(Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task ReleaseAsync_TelebirrFailure_CreatesAuditEntry()
    {
        var escrowItem = MakeEscrowItem(status: "escrowed");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        _mockTelebirrGateway.ReleaseFundsAsync(Arg.Any<ReleaseFundsRequest>())
            .Returns(new ReleaseFundsResponse
            {
                Success = false,
                ErrorCode = "TELEBIRR_RELEASE_FAILED"
            });

        var request = new ReleaseEscrowRequest
        {
            EscrowId = "escrow-001",
            Trigger = "delivery_confirmed",
            DeliveryId = DeliveryId,
            IdempotencyKey = $"system:escrow-001:release:1708171200000"
        };

        await _service.ReleaseAsync(request, "system");

        // release_failed audit entry
        await _mockAuditRepo.Received(1).AppendAsync(Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task RefundAsync_TelebirrFailure_CreatesAuditEntry()
    {
        var escrowItem = MakeEscrowItem(status: "escrowed");
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrowItem);

        _mockTelebirrGateway.RefundFundsAsync(Arg.Any<RefundFundsRequest>())
            .Returns(new RefundFundsResponse
            {
                Success = false,
                ErrorCode = "TELEBIRR_REFUND_FAILED"
            });

        var request = new RefundEscrowRequest
        {
            EscrowId = "escrow-001",
            Trigger = "delivery_timeout",
            IdempotencyKey = $"system:escrow-001:refund:1708257600000"
        };

        await _service.RefundAsync(request, "system");

        // refund_failed audit entry
        await _mockAuditRepo.Received(1).AppendAsync(Arg.Any<Dictionary<string, object>>());
    }

    // ===== Payout destination and identity at release (ESCROW_029) =====

    private static ReleaseEscrowRequest SystemRelease(string escrowId = "escrow-001") => new()
    {
        EscrowId = escrowId,
        Trigger = "delivery_confirmed",
        DeliveryId = DeliveryId,
        IdempotencyKey = $"system:{escrowId}:release:1708171200999"
    };

    [Fact]
    public async Task ReleaseAsync_FarmerPhoneNotVerified_IsBlockedBeforeTelebirr()
    {
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(MakeEscrowItem(status: "escrowed", amount: 5_000m,
            commission: 125m, farmerPayout: 4_875m));
        var userRepo = Substitute.For<IUserRepository>();
        userRepo.GetUserByIdAsync(BuyerId).Returns(MakeVerifiedUser(BuyerId, "buyer"));
        userRepo.GetUserByIdAsync(FarmerId).Returns(MakeVerifiedUser(FarmerId, "farmer") with { IsPhoneVerified = false });

        string? storedAt = null;
        _mockEscrowRepo.TrySetSettlementBlockReasonAsync("escrow-001", Arg.Any<string>(), "escrowed",
                "release:payout:phone_unverified", Arg.Do<string>(at => storedAt = at))
            .Returns(true);

        var result = await CreateServiceWithUserRepo(userRepo).ReleaseAsync(SystemRelease(), "system");

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_029", result.Error!.Code);
        await _mockTelebirrGateway.DidNotReceive().ReleaseFundsAsync(Arg.Any<ReleaseFundsRequest>());
        await _mockEscrowRepo.DidNotReceive().TryAcquireSettlementLockAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>());
        // ESC-10: the sweep's block is stored once per reason, and its one row sits at that time.
        Assert.NotNull(storedAt);
        await _mockAuditRepo.Received(1).AppendIfAbsentAsync(Arg.Is<Dictionary<string, object>>(
            e => e["action"].ToString() == "release_blocked_kyc"
                 && e["metadata"].ToString() == "code=ESCROW_029;reason=phone_unverified"
                 && e["timestamp"].ToString() == storedAt));
        await _mockAuditRepo.DidNotReceive().AppendAsync(Arg.Is<Dictionary<string, object>>(
            e => e["action"].ToString() == "release_blocked_kyc"));
    }

    [Fact]
    public async Task ReleaseAsync_SystemBlockAlreadyStored_WritesNoNewReason_AndReEnsuresTheRowAtTheStoredTime()
    {
        var escrow = MakeEscrowItem(status: "escrowed", amount: 5_000m, commission: 125m, farmerPayout: 4_875m);
        escrow[SettlementBlockFields.Reason] = "release:payout:phone_unverified";
        escrow[SettlementBlockFields.ReasonAt] = "2026-10-09T10:00:00.0000000Z";
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrow);
        var userRepo = Substitute.For<IUserRepository>();
        userRepo.GetUserByIdAsync(FarmerId).Returns(MakeVerifiedUser(FarmerId, "farmer") with { IsPhoneVerified = false });

        var result = await CreateServiceWithUserRepo(userRepo).ReleaseAsync(SystemRelease(), "system");

        Assert.Equal("ESCROW_029", result.Error!.Code);
        await _mockEscrowRepo.DidNotReceiveWithAnyArgs().TrySetSettlementBlockReasonAsync(default!, default!, default!, default!, default!);
        await _mockAuditRepo.Received(1).AppendIfAbsentAsync(Arg.Is<Dictionary<string, object>>(
            e => e["action"].ToString() == "release_blocked_kyc" && e["timestamp"].ToString() == "2026-10-09T10:00:00.0000000Z"));
        await _mockAuditRepo.DidNotReceive().AppendAsync(Arg.Any<Dictionary<string, object>>());
    }

    [Fact]
    public async Task ReleaseAsync_SystemBlockReasonChanged_StoresTheNewReason_AndAuditsItOnce()
    {
        var escrow = MakeEscrowItem(status: "escrowed");
        escrow[SettlementBlockFields.Reason] = "release:payout:phone_unverified";
        escrow[SettlementBlockFields.ReasonAt] = "2026-10-09T10:00:00.0000000Z";
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrow);
        var userRepo = Substitute.For<IUserRepository>();
        userRepo.GetUserByIdAsync(FarmerId).Returns(MakeUnverifiedFaydaUser(FarmerId, "farmer"));
        _mockEscrowRepo.TrySetSettlementBlockReasonAsync("escrow-001", Arg.Any<string>(), "escrowed",
                "release:payout:fayda_required", Arg.Any<string>())
            .Returns(true);

        await CreateServiceWithUserRepo(userRepo).ReleaseAsync(SystemRelease(), "system");

        await _mockAuditRepo.Received(1).AppendIfAbsentAsync(Arg.Is<Dictionary<string, object>>(
            e => e["action"].ToString() == "release_blocked_kyc"
                 && e["metadata"].ToString() == "code=ESCROW_029;reason=fayda_required"
                 && e["timestamp"].ToString() != "2026-10-09T10:00:00.0000000Z"));
    }

    [Fact]
    public async Task ReleaseAsync_SystemBlock_RowMovedOnBeforeTheReasonWasStored_AuditsNothing()
    {
        var escrow = MakeEscrowItem(status: "escrowed", amount: 5_000m, commission: 125m, farmerPayout: 4_875m);
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrow);
        _mockEscrowRepo.GetByIdAsync("escrow-001", true).Returns(MakeEscrowItem(status: "released"));
        var userRepo = Substitute.For<IUserRepository>();
        userRepo.GetUserByIdAsync(FarmerId).Returns(MakeVerifiedUser(FarmerId, "farmer") with { IsPhoneVerified = false });

        var result = await CreateServiceWithUserRepo(userRepo).ReleaseAsync(SystemRelease(), "system");

        Assert.Equal("ESCROW_029", result.Error!.Code);
        await _mockEscrowRepo.Received(1).TrySetSettlementBlockReasonAsync("escrow-001", Arg.Any<string>(), "escrowed",
            "release:payout:phone_unverified", Arg.Any<string>());
        await _mockAuditRepo.DidNotReceiveWithAnyArgs().AppendIfAbsentAsync(default!);
        await _mockAuditRepo.DidNotReceiveWithAnyArgs().AppendAsync(default!);
    }

    [Fact]
    public async Task ReleaseAsync_SystemBlock_LostAnswerOnOurOwnWrite_StillAuditsOnce()
    {
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(MakeEscrowItem(status: "escrowed", amount: 5_000m,
            commission: 125m, farmerPayout: 4_875m));
        string? sentAt = null;
        _mockEscrowRepo.TrySetSettlementBlockReasonAsync("escrow-001", Arg.Any<string>(), "escrowed",
                "release:payout:phone_unverified", Arg.Do<string>(at => sentAt = at))
            .Returns(false);
        // The SDK retried our committed write: the row carries our reason at our time.
        _mockEscrowRepo.GetByIdAsync("escrow-001", true).Returns(_ =>
        {
            var latest = MakeEscrowItem(status: "escrowed");
            latest[SettlementBlockFields.Reason] = "release:payout:phone_unverified";
            latest[SettlementBlockFields.ReasonAt] = sentAt!;
            return latest;
        });
        var userRepo = Substitute.For<IUserRepository>();
        userRepo.GetUserByIdAsync(FarmerId).Returns(MakeVerifiedUser(FarmerId, "farmer") with { IsPhoneVerified = false });

        await CreateServiceWithUserRepo(userRepo).ReleaseAsync(SystemRelease(), "system");

        await _mockAuditRepo.Received(1).AppendIfAbsentAsync(Arg.Is<Dictionary<string, object>>(
            e => e["action"].ToString() == "release_blocked_kyc" && e["timestamp"].ToString() == sentAt));
    }

    [Fact]
    public async Task ReleaseAsync_SystemBlock_MarkerWriteThrows_AnswerUnchanged_NothingAudited()
    {
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(MakeEscrowItem(status: "escrowed", amount: 5_000m,
            commission: 125m, farmerPayout: 4_875m));
        _mockEscrowRepo.TrySetSettlementBlockReasonAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(),
                Arg.Any<string>(), Arg.Any<string>())
            .ThrowsAsync(new ProvisionedThroughputExceededException("throttled"));
        var userRepo = Substitute.For<IUserRepository>();
        userRepo.GetUserByIdAsync(FarmerId).Returns(MakeVerifiedUser(FarmerId, "farmer") with { IsPhoneVerified = false });

        var result = await CreateServiceWithUserRepo(userRepo).ReleaseAsync(SystemRelease(), "system");

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_029", result.Error!.Code);
        await _mockAuditRepo.DidNotReceiveWithAnyArgs().AppendIfAbsentAsync(default!);
    }

    [Fact]
    public async Task ReleaseAsync_AdminBlocked_IsAuditedOnEveryAttempt_WithoutAStoredReason()
    {
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(MakeEscrowItem(status: "escrowed", amount: 5_000m,
            commission: 125m, farmerPayout: 4_875m));
        var userRepo = Substitute.For<IUserRepository>();
        userRepo.GetUserByIdAsync(FarmerId).Returns(MakeVerifiedUser(FarmerId, "farmer") with { IsPhoneVerified = false });
        var service = CreateServiceWithUserRepo(userRepo);
        var request = SystemRelease() with { Trigger = "admin_override" };

        await service.ReleaseAsync(request with { IdempotencyKey = "admin-7:escrow-001:release:1708171200001" },
            "admin-7", role: "admin", adminGroupVerified: true);
        await service.ReleaseAsync(request with { IdempotencyKey = "admin-7:escrow-001:release:1708171200002" },
            "admin-7", role: "admin", adminGroupVerified: true);

        await _mockAuditRepo.Received(2).AppendAsync(Arg.Is<Dictionary<string, object>>(
            e => e["action"].ToString() == "release_blocked_kyc" && e["actor"].ToString() == "admin-7"
                 && e["metadata"].ToString() == "code=ESCROW_029;reason=phone_unverified"));
        await _mockEscrowRepo.DidNotReceiveWithAnyArgs().TrySetSettlementBlockReasonAsync(default!, default!, default!, default!, default!);
    }

    [Theory]
    [InlineData("release:payout:phone_unverified", true)]
    [InlineData("release:trade:order_cancelled", false)]
    public async Task ReleaseAsync_PayoutGatePasses_ClearsOnlyItsOwnStoredReason(string stored, bool cleared)
    {
        var escrow = MakeEscrowItem(status: "escrowed");
        escrow[SettlementBlockFields.Reason] = stored;
        escrow[SettlementBlockFields.ReasonAt] = "2026-10-09T10:00:00.0000000Z";
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(escrow);
        _mockEscrowRepo.TryAcquireSettlementLockAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>())
            .Returns(true);
        _mockTelebirrGateway.ReleaseFundsAsync(Arg.Any<ReleaseFundsRequest>())
            .Returns(new ReleaseFundsResponse { Success = true, TelebirrRef = "TB-REL-1" });
        var userRepo = Substitute.For<IUserRepository>();
        userRepo.GetUserByIdAsync(FarmerId).Returns(MakeVerifiedUser(FarmerId, "farmer"));

        await CreateServiceWithUserRepo(userRepo).ReleaseAsync(SystemRelease(), "system");

        if (cleared)
        {
            await _mockEscrowRepo.Received(1).TryClearSettlementBlockReasonAsync("escrow-001", Arg.Any<string>(), stored);
        }
        else
        {
            await _mockEscrowRepo.DidNotReceiveWithAnyArgs().TryClearSettlementBlockReasonAsync(default!, default!, default!);
        }
    }

    [Fact]
    public async Task ReleaseAsync_LargeAmountFarmerWithoutFayda_IsBlocked()
    {
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(MakeEscrowItem(status: "escrowed"));
        var userRepo = Substitute.For<IUserRepository>();
        userRepo.GetUserByIdAsync(FarmerId).Returns(MakeUnverifiedFaydaUser(FarmerId, "farmer"));

        var result = await CreateServiceWithUserRepo(userRepo).ReleaseAsync(SystemRelease(), "system");

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_029", result.Error!.Code);
        Assert.Contains("Fayda", result.Error.Message);
        await _mockTelebirrGateway.DidNotReceive().ReleaseFundsAsync(Arg.Any<ReleaseFundsRequest>());
    }

    [Fact]
    public async Task ReleaseAsync_PaysTheFarmersRegisteredPhone_NotTheUserId()
    {
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(MakeEscrowItem(status: "escrowed"));
        var userRepo = Substitute.For<IUserRepository>();
        userRepo.GetUserByIdAsync(FarmerId).Returns(MakeVerifiedUser(FarmerId, "farmer"));

        var result = await CreateServiceWithUserRepo(userRepo).ReleaseAsync(SystemRelease(), "system");

        Assert.True(result.IsSuccess);
        await _mockTelebirrGateway.Received(1).ReleaseFundsAsync(
            Arg.Is<ReleaseFundsRequest>(r => r.FarmerPhone == "+251900000000" && r.Amount == 14_625m));
    }

    [Fact]
    public async Task ReleaseAsync_UnverifiedTrucker_LeavesTheTruckerLegPending()
    {
        var item = MakeEscrowItem(status: "escrowed", amount: 16_000m, commission: 400m, farmerPayout: 14_600m);
        item["truckerPayout"] = 1_000m;
        item["truckerId"] = "trucker-unverified";
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(item);
        var userRepo = Substitute.For<IUserRepository>();
        userRepo.GetUserByIdAsync(FarmerId).Returns(MakeVerifiedUser(FarmerId, "farmer"));
        userRepo.GetUserByIdAsync("trucker-unverified").Returns((UserDto?)null);

        var result = await CreateServiceWithUserRepo(userRepo).ReleaseAsync(SystemRelease(), "system");

        Assert.True(result.IsSuccess);
        await _mockTelebirrGateway.Received(1).ReleaseFundsAsync(Arg.Is<ReleaseFundsRequest>(r => r.Amount == 14_600m));
        await _mockTelebirrGateway.DidNotReceive().ReleaseFundsAsync(Arg.Is<ReleaseFundsRequest>(r => r.Amount == 1_000m));
    }

    [Fact]
    public async Task RefundAsync_RefundsTheBuyersRegisteredPhone()
    {
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(MakeEscrowItem(status: "escrowed"));
        var userRepo = Substitute.For<IUserRepository>();
        userRepo.GetUserByIdAsync(BuyerId).Returns(MakeVerifiedUser(BuyerId, "buyer") with { PhoneNumber = "+251933333333" });

        var result = await CreateServiceWithUserRepo(userRepo).RefundAsync(new RefundEscrowRequest
        {
            EscrowId = "escrow-001",
            Trigger = "delivery_timeout",
            Reason = "No delivery within 7 days.",
            IdempotencyKey = "system:escrow-001:refund:1708171200999"
        }, "system");

        Assert.True(result.IsSuccess);
        await _mockTelebirrGateway.Received(1).RefundFundsAsync(
            Arg.Is<RefundFundsRequest>(r => r.BuyerPhone == "+251933333333"));
    }

    // ===== ESC-13: money alarm lines =====

    private EscrowService CreateServiceCapturingAlarms(List<string> lines, IUserRepository? userRepo = null)
        => new(_mockEscrowRepo, _mockAuditRepo, _mockIdempotencyRepo, _mockTelebirrGateway, userRepo ?? _mockUserRepo)
        {
            AlarmLog = lines.Add
        };

    [Fact]
    public async Task ReleaseAsync_TelebirrFailure_LogsSettlementFailedToken()
    {
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(MakeEscrowItem(status: "escrowed"));
        _mockTelebirrGateway.ReleaseFundsAsync(Arg.Any<ReleaseFundsRequest>())
            .Returns(new ReleaseFundsResponse { Success = false, ErrorCode = "TELEBIRR_RELEASE_FAILED" });
        var lines = new List<string>();

        var result = await CreateServiceCapturingAlarms(lines).ReleaseAsync(SystemRelease(), "system");

        Assert.False(result.IsSuccess);
        Assert.Equal(
            new[] { "ESCROW_SETTLEMENT_FAILED escrowId=escrow-001 action=release_failed outcome=failed code=TELEBIRR_RELEASE_FAILED" },
            lines);
    }

    [Fact]
    public async Task ReleaseAsync_TelebirrTimeout_LogsUnknownOutcome()
    {
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(MakeEscrowItem(status: "escrowed"));
        _mockTelebirrGateway.ReleaseFundsAsync(Arg.Any<ReleaseFundsRequest>())
            .Returns(new ReleaseFundsResponse { Success = false, ErrorCode = "TELEBIRR_TIMEOUT" });
        QueueWritesSucceed();
        var lines = new List<string>();

        var result = await CreateServiceCapturingAlarms(lines).ReleaseAsync(SystemRelease(), "system");

        // After a timeout Telebirr may still have paid: the operator must check before paying by
        // hand, and (ESC-05) the escrow is parked for the admin with its lock, never retried.
        Assert.Equal(
            new[] { "ESCROW_SETTLEMENT_FAILED escrowId=escrow-001 action=release_failed outcome=unknown code=TELEBIRR_TIMEOUT" },
            lines);
        Assert.Equal(202, result.Error!.HttpStatus);
        await _mockEscrowRepo.DidNotReceive().ReleaseSettlementLockAsync(Arg.Any<string>(), Arg.Any<string>());
    }

    private void QueueWritesSucceed()
        => _mockEscrowRepo.TryQueueManualPayoutAsync(
                Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(), Arg.Any<string>(),
                Arg.Any<IReadOnlyList<ManualPayoutLegSeed>>(), Arg.Any<string>(), Arg.Any<string?>())
            .Returns(true);

    [Fact]
    public async Task ReleaseAsync_UnverifiedTrucker_AuditsTheBlockReason_WithoutAMoneyAlarm()
    {
        var item = MakeEscrowItem(status: "escrowed", amount: 16_000m, commission: 400m, farmerPayout: 14_600m);
        item["truckerPayout"] = 1_000m;
        item["truckerId"] = "trucker-unverified";
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(item);
        var userRepo = Substitute.For<IUserRepository>();
        userRepo.GetUserByIdAsync(FarmerId).Returns(MakeVerifiedUser(FarmerId, "farmer"));
        userRepo.GetUserByIdAsync("trucker-unverified").Returns((UserDto?)null);
        var lines = new List<string>();

        var result = await CreateServiceCapturingAlarms(lines, userRepo).ReleaseAsync(SystemRelease(), "system");

        // ESC-04: the farmer leg succeeds and the escrow stays released. A blocked trucker is a known
        // wait, like release_blocked_kyc: its reason is audited, and the overdue alarm (24 hours)
        // rather than a settlement failure says it is still owed.
        Assert.True(result.IsSuccess);
        Assert.Equal("released", result.Value!.Status);
        Assert.Empty(lines);
        // At a deterministic key (the time stored with the reason), so a later run re-ensures it.
        await _mockAuditRepo.Received(1).AppendIfAbsentAsync(Arg.Is<Dictionary<string, object>>(e =>
            (string)e["action"] == "trucker_release_blocked_kyc"
            && (string)e["metadata"] == "code=ESCROW_029;reason=profile_missing"));
        await _mockEscrowRepo.DidNotReceive().UpdateStatusAsync(Arg.Any<string>(), Arg.Any<string>(), "completed",
            Arg.Any<string?>(), Arg.Any<Dictionary<string, object>?>());
    }

    [Fact]
    public async Task ReleaseAsync_TruckerGatewayFailure_LogsTruckerReleaseFailed()
    {
        var item = MakeEscrowItem(status: "escrowed", amount: 16_000m, commission: 400m, farmerPayout: 14_600m);
        item["truckerPayout"] = 1_000m;
        item["truckerId"] = "trucker-001";
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(item);
        var userRepo = Substitute.For<IUserRepository>();
        userRepo.GetUserByIdAsync(FarmerId).Returns(MakeVerifiedUser(FarmerId, "farmer"));
        userRepo.GetUserByIdAsync("trucker-001").Returns(MakeVerifiedUser("trucker-001", "trucker"));
        _mockTelebirrGateway.ReleaseFundsAsync(Arg.Is<ReleaseFundsRequest>(r => r.Amount == 1_000m))
            .Returns(new ReleaseFundsResponse { Success = false, ErrorCode = "TELEBIRR_NETWORK" });
        QueueWritesSucceed();
        var lines = new List<string>();

        var result = await CreateServiceCapturingAlarms(lines, userRepo).ReleaseAsync(SystemRelease(), "system");

        // ESC-05: the trucker may be paid, so the leg waits for the admin instead of completing
        // with truckerPayoutPending.
        Assert.Equal(202, result.Error!.HttpStatus);
        Assert.Equal(
            new[] { "ESCROW_SETTLEMENT_FAILED escrowId=escrow-001 action=trucker_release_failed outcome=unknown code=TELEBIRR_NETWORK" },
            lines);
    }

    [Fact]
    public async Task RefundAsync_TelebirrFailure_LogsSettlementFailedToken()
    {
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(MakeEscrowItem(status: "escrowed"));
        _mockTelebirrGateway.RefundFundsAsync(Arg.Any<RefundFundsRequest>())
            .Returns(new RefundFundsResponse { Success = false, ErrorCode = "TELEBIRR_REFUND_FAILED" });
        var lines = new List<string>();

        var result = await CreateServiceCapturingAlarms(lines).RefundAsync(new RefundEscrowRequest
        {
            EscrowId = "escrow-001",
            Trigger = "delivery_timeout",
            Reason = "No delivery within 7 days.",
            IdempotencyKey = "system:escrow-001:refund:1708171200999"
        }, "system");

        Assert.False(result.IsSuccess);
        Assert.Equal(
            new[] { "ESCROW_SETTLEMENT_FAILED escrowId=escrow-001 action=refund_failed outcome=failed code=TELEBIRR_REFUND_FAILED" },
            lines);
    }

    [Fact]
    public async Task ReleaseAsync_Success_LogsNothing()
    {
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(MakeEscrowItem(status: "escrowed"));
        var lines = new List<string>();

        var result = await CreateServiceCapturingAlarms(lines).ReleaseAsync(SystemRelease(), "system");

        Assert.True(result.IsSuccess);
        Assert.Empty(lines);
    }

    [Fact]
    public async Task ReleaseAsync_FarmerIdentityBlocked_LogsNothing()
    {
        // release_blocked_kyc is a known wait for the farmer to verify, not a settlement failure.
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(MakeEscrowItem(status: "escrowed"));
        var userRepo = Substitute.For<IUserRepository>();
        userRepo.GetUserByIdAsync(FarmerId).Returns(MakeVerifiedUser(FarmerId, "farmer") with { IsPhoneVerified = false });
        var lines = new List<string>();

        var result = await CreateServiceCapturingAlarms(lines, userRepo).ReleaseAsync(SystemRelease(), "system");

        Assert.False(result.IsSuccess);
        Assert.Equal("ESCROW_029", result.Error!.Code);
        Assert.Empty(lines);
    }

    [Fact]
    public async Task ReleaseAsync_AuditWriteThrows_StillLogsToken()
    {
        _mockEscrowRepo.GetByIdAsync("escrow-001").Returns(MakeEscrowItem(status: "escrowed"));
        _mockTelebirrGateway.ReleaseFundsAsync(Arg.Any<ReleaseFundsRequest>())
            .Returns(new ReleaseFundsResponse { Success = false, ErrorCode = "TELEBIRR_RELEASE_FAILED" });
        _mockAuditRepo.AppendAsync(Arg.Is<Dictionary<string, object>>(e => e["action"].ToString() == "release_failed"))
            .ThrowsAsync(new Exception("audit table down"));
        var lines = new List<string>();

        await Assert.ThrowsAsync<Exception>(() => CreateServiceCapturingAlarms(lines).ReleaseAsync(SystemRelease(), "system"));

        // The line goes out before the audit write, so a dead audit table cannot hide the failure.
        Assert.Single(lines);
        Assert.StartsWith("ESCROW_SETTLEMENT_FAILED escrowId=escrow-001 action=release_failed", lines[0]);
    }
}
