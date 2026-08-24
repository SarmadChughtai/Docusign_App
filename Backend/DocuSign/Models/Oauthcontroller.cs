using System;
using System.Threading.Tasks;
using System.Web.Http;
using DocuSign.Models;
using DocuSign.Repositories;
using Google.Apis.Auth;

namespace DocuSign.Controllers
{
    public class GoogleLoginRequest
    {
        public string IdToken { get; set; }
    }

    // 🚀 Google sign-in. Follows the exact same response shape as
    // AccountController.Login() — same fields (token, expiresInMinutes,
    // userId, email, name) — so the frontend reuses identical
    // localStorage/redirect logic as regular email/password login.
    [RoutePrefix("api/account")]
    public class OAuthController : ApiController
    {
        private AuthRepository _authRepo = new AuthRepository();

        [HttpPost]
        [Route("google-login")]
        public async Task<IHttpActionResult> GoogleLogin([FromBody] GoogleLoginRequest request)
        {
            if (request == null || string.IsNullOrEmpty(request.IdToken))
            {
                return BadRequest("Google ID token missing.");
            }

            GoogleJsonWebSignature.Payload payload;
            try
            {
                var settings = new GoogleJsonWebSignature.ValidationSettings
                {
                    // 🔑 REPLACE with your OAuth Client ID from
                    // https://console.cloud.google.com/apis/credentials
                    Audience = new[] { "459129558296-m5nd8bn5vrahoau7v1ptao16oieffmq9.apps.googleusercontent.com" }
                };
                // ValidateAsync itself fetches Google's public keys and checks
                // signature + issuer + audience + expiry — that's the whole
                // "verification", no manual JWT parsing needed for Google.
                payload = await GoogleJsonWebSignature.ValidateAsync(request.IdToken, settings);
            }
            catch (InvalidJwtException)
            {
                return BadRequest("Invalid or expired Google token.");
            }

            if (!payload.EmailVerified)
            {
                return BadRequest("This Google account's email is not verified.");
            }

            return FinishOAuthLogin(payload.Email, payload.Name ?? payload.Email);
        }

        // Called by Google's success callback: find-or-create the user by
        // email, then issue a session token exactly like AccountController.Login().
        private IHttpActionResult FinishOAuthLogin(string email, string name)
        {
            var matchedUser = _authRepo.GetOrCreateOAuthUser(email, name, out bool isNewUser);
            if (matchedUser == null)
            {
                return InternalServerError(new Exception("Could not create or find a user account for this login."));
            }

            if (matchedUser.IsActive == false)
            {
                return BadRequest("Your account is blocked/deactivated.");
            }

            string secureToken = GenerateSimpleToken();
            _authRepo.logLoginHistory(matchedUser.ID);

            return Ok(new
            {
                message = isNewUser ? "Account created and logged in!" : "Login Successful",
                token = secureToken,
                expiresInMinutes = 30,
                expiresAt = DateTime.Now.AddMinutes(30).ToString("yyyy-MM-dd HH:mm:ss"),
                userId = matchedUser.ID,
                email = matchedUser.Email,
                name = matchedUser.Name,

                isNewUser = isNewUser
            });
        }

        private string GenerateSimpleToken()
        {
            byte[] timeBuffer = new byte[32];
            using (var rng = new System.Security.Cryptography.RNGCryptoServiceProvider())
            {
                rng.GetBytes(timeBuffer);
            }
            return Convert.ToBase64String(timeBuffer);
        }
    }
}