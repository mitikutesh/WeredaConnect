using System.Text.Json;
using FluentAssertions;
using WeredaConnect.Server.Helpers;
using Xunit;

namespace WeredaConnect.Server.Tests.Helpers;

/// <summary>
/// FUP-71: an order's <c>paymentMethod</c> is a known rail (<c>telebirr</c>, <c>cbe_transfer</c>) or
/// none (null or empty text); anything else is refused by the field rules. A none value leaves the
/// payload, so a create stores no method and an update keeps the stored one.
/// </summary>
public class OrderPaymentMethodTests
{
    private static JsonElement Json(string json) => JsonDocument.Parse(json).RootElement;

    [Theory]
    [InlineData("telebirr")]
    [InlineData("cbe_transfer")]
    public void KnownRails_AreAccepted_AsTextAndAsJson(string method)
    {
        OrderPaymentMethod.ValidationError(method).Should().BeNull();
        OrderPaymentMethod.ValidationError(Json($"\"{method}\"")).Should().BeNull();
    }

    [Fact]
    public void NoMethod_IsAccepted()
    {
        OrderPaymentMethod.ValidationError(null).Should().BeNull();
        OrderPaymentMethod.ValidationError(string.Empty).Should().BeNull();
        OrderPaymentMethod.ValidationError(Json("null")).Should().BeNull();
        OrderPaymentMethod.ValidationError(Json("\"\"")).Should().BeNull();
    }

    [Theory]
    [InlineData("mpesa")]
    [InlineData("Telebirr")]
    [InlineData("CBE_TRANSFER")]
    [InlineData(" telebirr")]
    [InlineData(" ")]
    public void OtherText_IsRefused(string method)
    {
        OrderPaymentMethod.ValidationError(method)
            .Should().Be("paymentMethod must be telebirr or cbe_transfer.");
        OrderPaymentMethod.ValidationError(Json(JsonSerializer.Serialize(method)))
            .Should().Be(OrderPaymentMethod.UnknownMessage);
    }

    [Theory]
    [InlineData("7")]
    [InlineData("true")]
    [InlineData("[\"telebirr\"]")]
    [InlineData("{\"rail\":\"telebirr\"}")]
    public void JsonThatIsNotText_IsRefused(string json)
    {
        OrderPaymentMethod.ValidationError(Json(json)).Should().Be(OrderPaymentMethod.UnknownMessage);
    }

    [Fact]
    public void DropWhenNone_RemovesNullAndEmpty_KeepsARail()
    {
        var nullText = new Dictionary<string, object> { { OrderPaymentMethod.Field, null! } };
        var empty = new Dictionary<string, object> { { OrderPaymentMethod.Field, Json("\"\"") } };
        var jsonNull = new Dictionary<string, object> { { OrderPaymentMethod.Field, Json("null") } };
        var rail = new Dictionary<string, object> { { OrderPaymentMethod.Field, Json("\"cbe_transfer\"") } };
        var absent = new Dictionary<string, object> { { "status", "created" } };

        OrderPaymentMethod.DropWhenNone(nullText);
        OrderPaymentMethod.DropWhenNone(empty);
        OrderPaymentMethod.DropWhenNone(jsonNull);
        OrderPaymentMethod.DropWhenNone(rail);
        OrderPaymentMethod.DropWhenNone(absent);

        nullText.Should().BeEmpty();
        empty.Should().BeEmpty();
        jsonNull.Should().BeEmpty();
        rail[OrderPaymentMethod.Field].ToString().Should().Be("cbe_transfer");
        absent.Should().ContainKey("status").And.HaveCount(1);
    }
}
