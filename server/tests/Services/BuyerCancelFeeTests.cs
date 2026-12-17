using FluentAssertions;
using WeredaConnect.Server.Services;
using Xunit;

namespace WeredaConnect.Server.Tests.Services;

/// <summary>The pure rules of the buyer's cancel fee (order-lifecycle.md 2.36.0).</summary>
public class BuyerCancelFeeTests
{
    private static Dictionary<string, object> Order(
        string status = "accepted", string farmer = "accepted", string? trucker = "accepted", object? rate = null) => new()
    {
        { "orderId", "order-1" }, { "status", status }, { "tripId", trucker == null ? "" : "trip-1" },
        { OrderCommitment.FulfillmentField, trucker == null ? OrderCommitment.Fulfillment.SelfPickup : OrderCommitment.Fulfillment.Trucker },
        { OrderCommitment.FarmerResponseField, farmer },
        { OrderCommitment.TruckerResponseField, trucker ?? OrderCommitment.Response.None },
        { "cropCost", "85.00" }, { "transportCost", trucker == null ? "0" : "10.00" }, { "commissionAmount", "5.00" },
        { BuyerCancelFee.RateField, rate ?? "0.01" }
    };

    [Fact]
    public void OnePercentOfEachLeg_85_10_5_Gives_085_010_005()
    {
        var fee = BuyerCancelFee.SharesOf(Order());

        fee.Should().Be(new CancelFeeShares(0.85m, 0.10m, 0.05m));
        fee!.Total.Should().Be(1.00m);
    }

    [Theory]
    [InlineData(OrderCommitment.Response.NotAsked)]
    [InlineData(OrderCommitment.Response.Pending)]
    public void ATruckerWhoHasNotAccepted_GetsNothing(string response)
        => BuyerCancelFee.SharesOf(Order("funded", trucker: response)).Should().Be(new CancelFeeShares(0.85m, 0m, 0.05m));

    [Fact]
    public void ASelfPickupOrder_HasNoTruckerShare()
        => BuyerCancelFee.SharesOf(Order(trucker: null)).Should().Be(new CancelFeeShares(0.85m, 0m, 0.05m));

    [Fact]
    public void BeforeTheFarmerAccepted_ThereIsNoFee()
        => BuyerCancelFee.SharesOf(Order("funded", farmer: OrderCommitment.Response.Pending)).Should().BeNull();

    [Fact]
    public void AnAcceptedOrder_WhoseAnswerWasNotStamped_StillHasTheFee()
        => BuyerCancelFee.SharesOf(Order(farmer: OrderCommitment.Response.Pending, trucker: OrderCommitment.Response.NotAsked))
            .Should().Be(new CancelFeeShares(0.85m, 0m, 0.05m), "the commitments were switched off before the farmer accepted");

    [Theory]
    [InlineData("created")]
    [InlineData("awaiting_transport")]
    [InlineData("in_transit")]
    [InlineData("delivered")]
    [InlineData("cancelled")]
    public void AtAnyOtherStatus_ThereIsNoFee(string status)
        => BuyerCancelFee.SharesOf(Order(status)).Should().BeNull();

    // The app computes the same amounts (mobile/test/core/models/buyer_cancel_fee_test.dart): a cent apart and every
    // cancel would be refused.
    [Theory]
    [InlineData("0.49", "0.00")]
    [InlineData("0.50", "0.01")]
    [InlineData("1.50", "0.02")]
    [InlineData("100.50", "1.01")]
    [InlineData("33.33", "0.33")]
    [InlineData("1234567.89", "12345.68")]
    public void HalfACent_RoundsUp(string crop, string share)
    {
        var order = Order();
        order["cropCost"] = crop;

        BuyerCancelFee.SharesOf(order)!.Farmer.Should().Be(decimal.Parse(share, System.Globalization.CultureInfo.InvariantCulture));
    }

    [Theory]
    [InlineData("0.01", "0.01")]
    [InlineData("0.1", "0.1")]
    [InlineData("0.005", "0.005")]
    [InlineData("0.11", null)]
    [InlineData("1", null)]
    [InlineData("0", null)]
    [InlineData("-0.01", null)]
    [InlineData("1%", null)]
    [InlineData("0,01", null)]
    [InlineData("", null)]
    [InlineData(null, null)]
    public void TheConfiguredRate_IsOffUnlessItIsAPlainRateUpToTenPercent(string? raw, string? rate)
        => BuyerCancelFee.ParseRate(raw).Should().Be(
            rate == null ? null : decimal.Parse(rate, System.Globalization.CultureInfo.InvariantCulture));

    [Theory]
    [InlineData("0.5")]
    [InlineData("0")]
    [InlineData("not a number")]
    public void AStoredRateThatCannotBeRight_IsNoFee(string rate)
    {
        BuyerCancelFee.AppliesTo(Order(rate: rate)).Should().BeFalse();
        BuyerCancelFee.SharesOf(Order(rate: rate)).Should().BeNull();
    }

    [Fact]
    public void TheShares_SurviveTheEscrowRow()
    {
        var fee = new CancelFeeShares(0.85m, 0.10m, 0.05m);

        CancelFeeShares.From(new Dictionary<string, object> { { "cancelFee", fee.ToMap() } }).Should().Be(fee);
        CancelFeeShares.From(new Dictionary<string, object>()).Should().BeNull();
        CancelFeeShares.From(new Dictionary<string, object>
        {
            { "cancelFee", new Dictionary<string, object> { { "farmer", "0.85" } } }
        }).Should().BeNull("a fee with a missing part is unreadable, never a smaller fee");
    }

    [Theory]
    [InlineData("cancelled", "buyer_cancelled", true)]
    [InlineData("cancelled", "buyer_no_show", true)]
    [InlineData("cancelled", "transport_failed", false)]
    [InlineData("cancelled", "farmer_no_show", false)]
    [InlineData("accepted", "buyer_cancelled", false)]
    public void OnlyTheBuyersOwnDoing_CountsAsABuyerCancel(string status, string reason, bool counts)
        => BuyerCancelFee.IsBuyerCancel(new Dictionary<string, object> { { "status", status }, { "cancelReason", reason } })
            .Should().Be(counts);
}
