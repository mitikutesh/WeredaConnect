using Amazon.Lambda.RuntimeSupport;
using Amazon.Lambda.Serialization.SystemTextJson;
using WeredaConnect.Server.Functions;

namespace WeredaConnect.Server;

/// <summary>
/// Lambda Native AOT bootstrap entry point.
/// Routes incoming invocations to the correct function handler
/// based on the FUNCTION_HANDLER environment variable.
///
/// Each Lambda is deployed with its own FUNCTION_HANDLER value:
///   RegisterFunction, FaydaVerifyFunction, LoginFunction,
///   RefreshFunction, LogoutFunction, HealthCheckFunction
/// </summary>
public static class Program
{
    public static async Task Main()
    {
        var handler = Environment.GetEnvironmentVariable("FUNCTION_HANDLER")
                      ?? Environment.GetEnvironmentVariable("AWS_LAMBDA_FUNCTION_NAME")
                      ?? "HealthCheckFunction";

        var serializer = new SourceGeneratorLambdaJsonSerializer<AppJsonContext>();

        using var handlerWrapper = ResolveHandler(handler, serializer);
        var bootstrap = new LambdaBootstrap(handlerWrapper);
        await bootstrap.RunAsync();
    }

    private static HandlerWrapper ResolveHandler(string handler, SourceGeneratorLambdaJsonSerializer<AppJsonContext> serializer)
    {
        return handler switch
        {
            var h when h.Contains("RegisterFunction") =>
                HandlerWrapper.GetHandlerWrapper<APIGatewayProxyRequest, APIGatewayProxyResponse>(
                    new RegisterFunction().FunctionHandler, serializer),

            var h when h.Contains("VerifyOtpFunction") =>
                HandlerWrapper.GetHandlerWrapper<APIGatewayProxyRequest, APIGatewayProxyResponse>(
                    new VerifyOtpFunction().FunctionHandler, serializer),

            var h when h.Contains("FaydaVerifyFunction") =>
                HandlerWrapper.GetHandlerWrapper<APIGatewayProxyRequest, APIGatewayProxyResponse>(
                    new FaydaVerifyFunction().FunctionHandler, serializer),

            var h when h.Contains("LoginFunction") =>
                HandlerWrapper.GetHandlerWrapper<APIGatewayProxyRequest, APIGatewayProxyResponse>(
                    new LoginFunction().FunctionHandler, serializer),

            var h when h.Contains("RefreshFunction") =>
                HandlerWrapper.GetHandlerWrapper<APIGatewayProxyRequest, APIGatewayProxyResponse>(
                    new RefreshFunction().FunctionHandler, serializer),

            var h when h.Contains("LogoutFunction") =>
                HandlerWrapper.GetHandlerWrapper<APIGatewayProxyRequest, APIGatewayProxyResponse>(
                    new LogoutFunction().FunctionHandler, serializer),

            var h when h.Contains("SyncFunction") =>
                HandlerWrapper.GetHandlerWrapper<APIGatewayProxyRequest, APIGatewayProxyResponse>(
                    new SyncFunction().FunctionHandler, serializer),

            // crop-listing-api 1.6.0: S3 ObjectCreated on the crop photo incoming bucket (raw Stream
            // in, parsed with JsonDocument; S3 ignores the async result, so nothing comes out).
            var h when h.Contains("CropPhotoProcessorFunction") =>
                HandlerWrapper.GetHandlerWrapper(
                    (Func<Stream, ILambdaContext, Task>)new CropPhotoProcessorFunction().HandleAsync),

            var h when h.Contains("CropFunction") =>
                HandlerWrapper.GetHandlerWrapper<APIGatewayProxyRequest, APIGatewayProxyResponse>(
                    new CropFunction().FunctionHandler, serializer),

            var h when h.Contains("TripFunction") =>
                HandlerWrapper.GetHandlerWrapper<APIGatewayProxyRequest, APIGatewayProxyResponse>(
                    new TripFunction().FunctionHandler, serializer),

            var h when h.Contains("MatchFunction") =>
                HandlerWrapper.GetHandlerWrapper<APIGatewayProxyRequest, APIGatewayProxyResponse>(
                    new MatchFunction().FunctionHandler, serializer),

            var h when h.Contains("DeviceTokenFunction") =>
                HandlerWrapper.GetHandlerWrapper<APIGatewayProxyRequest, APIGatewayProxyResponse>(
                    new DeviceTokenFunction().FunctionHandler, serializer),

            // DynamoDB Streams consumer: raw Stream in (AOT — parses the event
            // with JsonDocument rather than the typed DynamoDBEvent), raw Stream
            // out carrying the partial-batch-response JSON so failed records retry.
            var h when h.Contains("CropMatchStreamFunction") =>
                HandlerWrapper.GetHandlerWrapper(
                    (Func<Stream, ILambdaContext, Task<Stream>>)new CropMatchStreamFunction().ProcessStreamAsync),

            var h when h.Contains("DeliveryFunction") =>
                HandlerWrapper.GetHandlerWrapper<APIGatewayProxyRequest, APIGatewayProxyResponse>(
                    new DeliveryFunction().FunctionHandler, serializer),

            var h when h.Contains("EscrowCronFunction") =>
                HandlerWrapper.GetHandlerWrapper<APIGatewayProxyRequest, APIGatewayProxyResponse>(
                    new EscrowCronFunction().FunctionHandler, serializer),

            var h when h.Contains("AdminFunction") =>
                HandlerWrapper.GetHandlerWrapper<APIGatewayProxyRequest, APIGatewayProxyResponse>(
                    new AdminFunction().FunctionHandler, serializer),

            // ESC-21: DynamoDB Streams consumer for the orders/deliveries/escrows tables (raw Stream
            // in/out, like CropMatchStreamFunction). Checked BEFORE the Order* handlers so the
            // substring match is unambiguous.
            var h when h.Contains("OrderNotifyStreamFunction") =>
                HandlerWrapper.GetHandlerWrapper(
                    (Func<Stream, ILambdaContext, Task<Stream>>)new OrderNotifyStreamFunction().ProcessStreamAsync),

            // ESC-28: the second orders stream consumer (raw Stream in/out like the other stream
            // consumers); records reputation events. Its name holds no other handler's name.
            var h when h.Contains("ReputationStreamFunction") =>
                HandlerWrapper.GetHandlerWrapper(
                    (Func<Stream, ILambdaContext, Task<Stream>>)new ReputationStreamFunction().ProcessStreamAsync),

            // ESC-21: GET /notifications (the inbox the stream consumer fills).
            var h when h.Contains("NotificationFunction") =>
                HandlerWrapper.GetHandlerWrapper<APIGatewayProxyRequest, APIGatewayProxyResponse>(
                    new NotificationFunction().FunctionHandler, serializer),

            // FRD-19: the hourly AI advisory run (fraud spec section 21). It invokes the separate non-AOT
            // reviewer Lambda; this bootstrap never calls the Claude API.
            var h when h.Contains("FraudAdvisoryCronFunction") =>
                HandlerWrapper.GetHandlerWrapper<APIGatewayProxyRequest, APIGatewayProxyResponse>(
                    new FraudAdvisoryCronFunction().FunctionHandler, serializer),

            var h when h.Contains("OrderCronFunction") =>
                HandlerWrapper.GetHandlerWrapper<APIGatewayProxyRequest, APIGatewayProxyResponse>(
                    new OrderCronFunction().FunctionHandler, serializer),

            var h when h.Contains("OrderFunction") =>
                HandlerWrapper.GetHandlerWrapper<APIGatewayProxyRequest, APIGatewayProxyResponse>(
                    new OrderFunction().FunctionHandler, serializer),

            // ESC-29: GET /reputation/* and the appeal (reputation-api.md sections 2 to 6). The
            // stream consumer above is matched first; its name does not hold this one.
            var h when h.Contains("ReputationFunction") =>
                HandlerWrapper.GetHandlerWrapper<APIGatewayProxyRequest, APIGatewayProxyResponse>(
                    new ReputationFunction().FunctionHandler, serializer),

            var h when h.Contains("RatingFunction") =>
                HandlerWrapper.GetHandlerWrapper<APIGatewayProxyRequest, APIGatewayProxyResponse>(
                    new RatingFunction().FunctionHandler, serializer),

            // DynamoDB Streams consumer (raw Stream in/out, like CropMatchStreamFunction).
            // Checked BEFORE MessageFunction so the substring match is unambiguous.
            var h when h.Contains("MessageStreamFunction") =>
                HandlerWrapper.GetHandlerWrapper(
                    (Func<Stream, ILambdaContext, Task<Stream>>)new MessageStreamFunction().ProcessStreamAsync),

            var h when h.Contains("MessageFunction") =>
                HandlerWrapper.GetHandlerWrapper<APIGatewayProxyRequest, APIGatewayProxyResponse>(
                    new MessageFunction().FunctionHandler, serializer),

            var h when h.Contains("TelebirrWebhookFunction") =>
                HandlerWrapper.GetHandlerWrapper<APIGatewayProxyRequest, APIGatewayProxyResponse>(
                    new TelebirrWebhookFunction().FunctionHandler, serializer),

            var h when h.Contains("EscrowFunction") =>
                HandlerWrapper.GetHandlerWrapper<APIGatewayProxyRequest, APIGatewayProxyResponse>(
                    new EscrowFunction().FunctionHandler, serializer),

            var h when h.Contains("PasswordResetFunction") =>
                HandlerWrapper.GetHandlerWrapper<APIGatewayProxyRequest, APIGatewayProxyResponse>(
                    new PasswordResetFunction().FunctionHandler, serializer),

            // ACC-02: DELETE /user/account and its completion sweep (two Lambdas, one handler).
            var h when h.Contains("AccountDeletionFunction") =>
                HandlerWrapper.GetHandlerWrapper<APIGatewayProxyRequest, APIGatewayProxyResponse>(
                    new AccountDeletionFunction().FunctionHandler, serializer),

            var h when h.Contains("HealthCheckFunction") =>
                HandlerWrapper.GetHandlerWrapper(
                    (Func<APIGatewayProxyRequest, ILambdaContext, APIGatewayProxyResponse>)
                        new HealthCheckFunction().FunctionHandler, serializer),

            _ => throw new InvalidOperationException(
                $"Unknown handler: '{handler}'. Set FUNCTION_HANDLER to a valid function name.")
        };
    }
}
