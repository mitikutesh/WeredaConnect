using WeredaConnect.Server.Helpers;

// Assembly attribute to enable AOT-compatible Lambda JSON serialization.
// Uses source-generated serialization instead of reflection-based DefaultLambdaJsonSerializer.
[assembly: LambdaSerializer(typeof(Amazon.Lambda.Serialization.SystemTextJson.SourceGeneratorLambdaJsonSerializer<WeredaConnect.Server.Functions.HealthCheckJsonContext>))]

namespace WeredaConnect.Server.Functions;

/// <summary>
/// JSON source generator context for HealthCheck function types.
/// Only registers types specific to this function — shared types
/// (APIGatewayProxyRequest/Response) are in AppJsonContext.
/// </summary>
[JsonSerializable(typeof(HealthCheckResponse))]
[JsonSourceGenerationOptions(
    PropertyNamingPolicy = JsonKnownNamingPolicy.CamelCase,
    DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull,
    WriteIndented = false)]
public partial class HealthCheckJsonContext : JsonSerializerContext
{
}

/// <summary>
/// Health check Lambda function for monitoring and cold-start optimization.
/// Target: <2 seconds cold start on ARM64.
/// </summary>
public class HealthCheckFunction
{
    /// <summary>Whether this deployment is the Lite release (lite-mode.md). A test sets it instead of the environment.</summary>
    public bool Lite { get; init; } = LiteFlags.IsLite;

    /// <summary>
    /// Lambda function handler for health check endpoint.
    /// </summary>
    public APIGatewayProxyResponse FunctionHandler(APIGatewayProxyRequest request, ILambdaContext context)
    {
        context.Logger.LogInformation("Health check invoked");

        var response = new HealthCheckResponse
        {
            Status = "healthy",
            Timestamp = DateTime.UtcNow,
            Edition = LiteFlags.EditionFor(Lite)
        };

        return new APIGatewayProxyResponse
        {
            StatusCode = 200,
            Body = JsonSerializer.Serialize(response, HealthCheckJsonContext.Default.HealthCheckResponse),
            Headers = new Dictionary<string, string>
            {
                { "Content-Type", "application/json" },
                { "Strict-Transport-Security", "max-age=63072000; includeSubDomains; preload" },
                { "X-Content-Type-Options", "nosniff" },
                { "X-Frame-Options", "DENY" },
                { "Cache-Control", "no-store" }
            }
        };
    }

}

/// <summary>
/// Health check response model.
/// Uses System.Text.Json source generators for AOT compatibility.
/// </summary>
public record HealthCheckResponse
{
    public required string Status { get; init; }
    public required DateTime Timestamp { get; init; }

    /// <summary>
    /// Which product answers: <c>lite</c> or <c>full</c>. The edition only: no version and no commit,
    /// this route is public.
    /// </summary>
    public string? Edition { get; init; }
}
