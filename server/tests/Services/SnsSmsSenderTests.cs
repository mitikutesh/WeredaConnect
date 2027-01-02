using Amazon.SimpleNotificationService;
using Amazon.SimpleNotificationService.Model;
using FluentAssertions;
using NSubstitute;
using NSubstitute.ExceptionExtensions;
using WeredaConnect.Server.RateLimiting;
using WeredaConnect.Server.Services;
using Xunit;

namespace WeredaConnect.Server.Tests.Services;

/// <summary>WC-281: the SMS sender under the system-wide daily ceiling.</summary>
public class SnsSmsSenderTests
{
    private const string Phone = "+251911000001";

    private readonly IAmazonSimpleNotificationService _sns = Substitute.For<IAmazonSimpleNotificationService>();
    private readonly ISmsDailyCap _cap = Substitute.For<ISmsDailyCap>();

    public SnsSmsSenderTests()
    {
        _cap.TryReserveAsync().Returns(true);
        _sns.PublishAsync(Arg.Any<PublishRequest>(), Arg.Any<CancellationToken>()).Returns(new PublishResponse());
    }

    [Fact]
    public async Task UnderTheCeiling_TheSmsLeaves_AndItsUnitIsKept()
    {
        var sent = await new SnsSmsSender(_sns, enabled: true, _cap).SendAsync(Phone, "code 123456");

        sent.Should().BeTrue();
        await _cap.Received(1).TryReserveAsync();
        await _cap.DidNotReceive().ReleaseAsync();
        await _sns.Received(1).PublishAsync(
            Arg.Is<PublishRequest>(r => r.PhoneNumber == Phone && r.Message == "code 123456"), Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task AtTheCeiling_NothingIsPublished_AndTheAnswerIsThatOfAFailedSend()
    {
        _cap.TryReserveAsync().Returns(false);

        var sent = await new SnsSmsSender(_sns, enabled: true, _cap).SendAsync(Phone, "code 123456");

        sent.Should().BeFalse();
        _sns.ReceivedCalls().Should().BeEmpty();
        await _cap.DidNotReceive().ReleaseAsync();
    }

    [Fact]
    public async Task ADisabledSender_SendsNothing_AndCountsNothing()
    {
        var sent = await new SnsSmsSender(_sns, enabled: false, _cap).SendAsync(Phone, "code 123456");

        sent.Should().BeFalse();
        _cap.ReceivedCalls().Should().BeEmpty();
        _sns.ReceivedCalls().Should().BeEmpty();
    }

    [Fact]
    public async Task APublishThatFails_GivesItsUnitBack()
    {
        _sns.PublishAsync(Arg.Any<PublishRequest>(), Arg.Any<CancellationToken>())
            .ThrowsAsync(new AmazonSimpleNotificationServiceException("throttled"));

        var sent = await new SnsSmsSender(_sns, enabled: true, _cap).SendAsync(Phone, "code 123456");

        sent.Should().BeFalse();
        await _cap.Received(1).ReleaseAsync();
    }

    [Fact]
    public async Task WithoutACeiling_TheSenderWorksAsBefore()
    {
        (await new SnsSmsSender(_sns, enabled: true).SendAsync(Phone, "hello")).Should().BeTrue();
    }
}
