using System;
using System.IO;
using System.IO.Compression;
using System.Net;
using System.Net.Http;
using System.Net.Sockets;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using Indexsafe.Api.Data;
using Indexsafe.Api.Services;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.ResponseCompression;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.FileProviders;
using Microsoft.Extensions.Hosting;
using Microsoft.IdentityModel.Tokens;
using Scalar.AspNetCore;

// High-concurrency optimization: Pre-warm thread pool for 1,600+ concurrent requests
ThreadPool.SetMinThreads(workerThreads: 256, completionPortThreads: 256);

var builder = WebApplication.CreateBuilder(new WebApplicationOptions
{
    Args = args,
    ContentRootPath = AppContext.BaseDirectory
});

// Configure Kestrel to listen on 0.0.0.0 and port 7071 (or from config)
var configuredUrl = builder.Configuration["Urls"];
int port = 7302;
if (!string.IsNullOrEmpty(configuredUrl) && Uri.TryCreate(configuredUrl.Split(';')[0], UriKind.Absolute, out var parsedUri))
{
    port = parsedUri.Port;
}
else if (builder.Environment.IsDevelopment())
{
    port = 7302;
}

builder.WebHost.ConfigureKestrel(serverOptions =>
{
    serverOptions.AddServerHeader = false;
    serverOptions.Limits.MaxRequestBodySize = 52428800; // 50 MB
    serverOptions.Limits.MaxConcurrentConnections = 3000;
    serverOptions.Limits.MaxConcurrentUpgradedConnections = 3000;
    serverOptions.Limits.KeepAliveTimeout = TimeSpan.FromMinutes(2);
    serverOptions.Limits.RequestHeadersTimeout = TimeSpan.FromSeconds(30);
    serverOptions.Listen(System.Net.IPAddress.Any, port);
});


// 1. Connection string & SQL Server DbContext with Connection Pooling
var connectionString = Environment.GetEnvironmentVariable("DATABASE_CONNECTION_STRING")
    ?? Environment.GetEnvironmentVariable("ConnectionStrings__DefaultConnection")
    ?? builder.Configuration.GetConnectionString("DefaultConnection");
builder.Services.AddDbContextPool<AppDbContext>(options =>
    options.UseSqlServer(connectionString, sqlServerOptionsAction =>
        sqlServerOptionsAction.EnableRetryOnFailure(
            maxRetryCount: 10,
            maxRetryDelay: TimeSpan.FromSeconds(3),
            errorNumbersToAdd: null)), poolSize: 1024);

// 2. JWT Bearer Authentication
var jwtSecret = Environment.GetEnvironmentVariable("JWT_SECRET")
    ?? Environment.GetEnvironmentVariable("Jwt__Secret")
    ?? builder.Configuration["Jwt:Secret"]
    ?? "Indexsafe_Evolution_Secret_Key_2026_Enterprise_K3_Mining_Auth_Tokens_Min32Chars!";
var jwtIssuer = Environment.GetEnvironmentVariable("JWT_ISSUER")
    ?? builder.Configuration["Jwt:Issuer"]
    ?? "Indexsafe.Api";
var jwtAudience = Environment.GetEnvironmentVariable("JWT_AUDIENCE")
    ?? builder.Configuration["Jwt:Audience"]
    ?? "Indexsafe.Mobile";

builder.Services.AddAuthentication(options =>
{
    options.DefaultAuthenticateScheme = JwtBearerDefaults.AuthenticationScheme;
    options.DefaultChallengeScheme = JwtBearerDefaults.AuthenticationScheme;
})
.AddJwtBearer(options =>
{
    // Token validation happens on the API itself; production traffic is
    // terminated by the HTTPS reverse proxy.
    options.RequireHttpsMetadata = !builder.Environment.IsDevelopment();
    options.SaveToken = true;
    options.TokenValidationParameters = new TokenValidationParameters
    {
        ValidateIssuer = true,
        ValidIssuer = jwtIssuer,
        ValidateAudience = true,
        ValidAudience = jwtAudience,
        ValidateLifetime = true,
        ValidateIssuerSigningKey = true,
        IssuerSigningKey = new SymmetricSecurityKey(Encoding.UTF8.GetBytes(jwtSecret)),
        ClockSkew = TimeSpan.FromMinutes(5)
    };
    options.Events = new JwtBearerEvents
    {
        OnChallenge = async context =>
        {
            context.HandleResponse();
            context.Response.StatusCode = StatusCodes.Status401Unauthorized;
            context.Response.ContentType = "application/json";
            await context.Response.WriteAsync("{\"status\":false,\"message\":\"Sesi login Anda telah berakhir atau token tidak valid. Silakan login kembali.\"}");
        }
    };
});

// 3. Dependency Injection Services
builder.Services.AddSingleton<SyncMonitorService>();
builder.Services.AddScoped<CompanyHierarchyService>();
builder.Services.AddScoped<JwtService>();
builder.Services.AddSingleton<ImageUploadService>();
builder.Services.AddScoped<PermitService>();
builder.Services.AddScoped<BimaApprovalService>();
builder.Services.AddScoped<SpecialPermitService>();
builder.Services.AddSingleton<IndeximRosterService>();
builder.Services.AddHttpClient();
builder.Services.ConfigureHttpClientDefaults(http =>
{
    http.ConfigurePrimaryHttpMessageHandler(() => new SocketsHttpHandler
    {
        // Prevent reusing stale pooled TLS sockets after remote host/firewall idle-reset (SocketException 10054)
        PooledConnectionIdleTimeout = TimeSpan.FromSeconds(15),
        PooledConnectionLifetime = TimeSpan.FromMinutes(2),
        ConnectTimeout = TimeSpan.FromSeconds(5),
        AutomaticDecompression = DecompressionMethods.All
    });
    http.AddHttpMessageHandler(() => new TransientConnectionResetRetryHandler());
});
builder.Services.AddMemoryCache();

// 4. Controllers & JSON settings
builder.Services.AddControllers()
    .AddJsonOptions(options =>
    {
        options.JsonSerializerOptions.PropertyNamingPolicy = System.Text.Json.JsonNamingPolicy.CamelCase;
        options.JsonSerializerOptions.DefaultIgnoreCondition = System.Text.Json.Serialization.JsonIgnoreCondition.WhenWritingNull;
    });

// 5. CORS configuration (allowing mobile apps, emulators, web clients)
builder.Services.AddCors(options =>
{
    options.AddPolicy("AllowAll", policy =>
    {
        policy.AllowAnyOrigin()
              .AllowAnyMethod()
              .AllowAnyHeader();
    });
});

// 6. Native .NET 10 OpenAPI
builder.Services.AddOpenApi();

// 7. High-concurrency response compression (reduces network payload up to 80%)
builder.Services.AddResponseCompression(options =>
{
    options.EnableForHttps = true;
    options.Providers.Add<BrotliCompressionProvider>();
    options.Providers.Add<GzipCompressionProvider>();
});
builder.Services.Configure<BrotliCompressionProviderOptions>(options =>
{
    options.Level = CompressionLevel.Fastest;
});
builder.Services.Configure<GzipCompressionProviderOptions>(options =>
{
    options.Level = CompressionLevel.Fastest;
});

var app = builder.Build();

app.UseResponseCompression();

// Enable interactive API Documentation (Scalar UI) at /scalar/v1 only in Development
if (app.Environment.IsDevelopment())
{
    app.MapOpenApi();
    app.MapScalarApiReference(options =>
    {
        options.WithTitle("Indexsafe Evolution API");
        options.WithTheme(ScalarTheme.Moon);
    });
}

app.UseCors("AllowAll");

// Security Headers Middleware (OWASP recommended defense-in-depth)
app.Use(async (context, next) =>
{
    context.Response.OnStarting(() =>
    {
        context.Response.Headers["X-Content-Type-Options"] = "nosniff";
        context.Response.Headers["X-Frame-Options"] = "SAMEORIGIN";
        context.Response.Headers["X-XSS-Protection"] = "1; mode=block";
        context.Response.Headers["Referrer-Policy"] = "strict-origin-when-cross-origin";
        return Task.CompletedTask;
    });
    await next();
});

// Serve Default Files (index.html at root /) and Static Files
app.UseDefaultFiles();
app.UseStaticFiles();

// Also serve physical uploaded files from C:\MinePermitFiles\MBS or configured StoragePath if available
var configuredUploadPath = builder.Configuration["UploadSettings:StoragePath"];
var externalUploadPath = (!string.IsNullOrEmpty(configuredUploadPath) && Directory.Exists(configuredUploadPath))
    ? configuredUploadPath
    : (Directory.Exists(@"C:\MinePermitFiles\MBS") ? @"C:\MinePermitFiles\MBS" : null);

if (!string.IsNullOrEmpty(externalUploadPath))
{
    app.UseStaticFiles(new StaticFileOptions
    {
        FileProvider = new PhysicalFileProvider(externalUploadPath),
        RequestPath = "/uploads"
    });
}

app.UseAuthentication();
app.UseAuthorization();

app.MapControllers();

app.Run();

/// <summary>
/// Retries idempotent GET/HEAD requests once when a pooled socket was forcibly closed (WSAECONNRESET 10054).
/// </summary>
internal sealed class TransientConnectionResetRetryHandler : DelegatingHandler
{
    protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
    {
        try
        {
            return await base.SendAsync(request, cancellationToken);
        }
        catch (HttpRequestException ex) when (ShouldRetry(request, ex, cancellationToken))
        {
            return await base.SendAsync(request, cancellationToken);
        }
    }

    private static bool ShouldRetry(HttpRequestMessage request, Exception ex, CancellationToken cancellationToken)
    {
        if (cancellationToken.IsCancellationRequested || request.Content != null)
            return false;

        if (request.Method != HttpMethod.Get && request.Method != HttpMethod.Head)
            return false;

        for (var current = ex; current != null; current = current.InnerException)
        {
            if (current is SocketException sockEx &&
                (sockEx.SocketErrorCode == SocketError.ConnectionReset ||
                 sockEx.SocketErrorCode == SocketError.ConnectionAborted))
            {
                return true;
            }
        }
        return false;
    }
}
