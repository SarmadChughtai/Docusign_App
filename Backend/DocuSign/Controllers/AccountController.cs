using System;
using System.Collections.Generic;
using System.Linq;
using System.Web;
using System.Security.Cryptography;
using System.Web.Http;
using DocuSign.Models;
using DocuSign.Repositories;

namespace DocuSign.Controllers
{
    [RoutePrefix("api/account")]
    public class AccountController : ApiController
    {
        private AuthRepository _authRepo = new AuthRepository();

        [HttpPost]
        [Route("signup")]
        public IHttpActionResult Signup([FromBody] user model)
        {
            if (model == null || String.IsNullOrEmpty(model.Email) || String.IsNullOrEmpty(model.Password))
            {
                return BadRequest("No Field Can be Empty ");
            }
            if (_authRepo.IsEmailRegistered(model.Email))
            {
                return BadRequest("Email is already in the system");
            }
            int newUserId = _authRepo.RegisterUser(model.Email, model.Name, model.Password);
            if (newUserId <= 0)
            {
                return InternalServerError();
            }

            return Ok(new { message = "Signup Completed!", userId = newUserId });
        }

        [HttpPost]
        [Route("login")]
        public IHttpActionResult Login([FromBody] user model)
        {

            if (model == null || string.IsNullOrEmpty(model.Email) || string.IsNullOrEmpty(model.Password))
            {
                return BadRequest("Email and Password should not be empty.");
            }

            var matchedUser = _authRepo.ValidateUser(model.Email, model.Password);
            if (matchedUser == null)
            {
                return BadRequest("Wrong Email and Password!");
            }

            if (matchedUser.IsActive == false)
            {
                return BadRequest("Your account is block/deactive .");
            }

            string secureToken = GenerateSimpleToken();

            _authRepo.logLoginHistory(matchedUser.ID);

            return Ok(new
            {
                message = "Login Succesfull ",
                token = secureToken,
                expiresInMinutes = 30,
                expiresAt = DateTime.Now.AddMinutes(30).ToString("yyyy-MM-dd HH:mm:ss"),
                userId = matchedUser.ID,
                email = matchedUser.Email,
                name = matchedUser.Name
            });
        }


        [HttpGet]
        [Route("users")]
        public IHttpActionResult GetAllUsers()
        {
            var users = _authRepo.GetAllUsers();
            var result = users.Select(u => new
            {
                id = u.ID,
                email = u.Email,
                name = u.Name
            });
            return Ok(result);
        }

        [HttpPost]
        [Route("forgot-password")]
        public IHttpActionResult ForgotPassword([FromBody] ForgotPasswordRequest model)
        {
            if (model == null || string.IsNullOrEmpty(model.Email))
            {
                return BadRequest("Email is required.");
            }

            var matchedUser = _authRepo.GetUserByEmail(model.Email);

            
            if (matchedUser != null)
            {
                string resetToken = GenerateUrlSafeToken();
                DateTime expiry = DateTime.Now.AddMinutes(30);

                _authRepo.SavePasswordResetToken(matchedUser.ID, resetToken, expiry);

                
                string resetLink = $"http://127.0.0.1:5500/reset_password.html?token={Uri.EscapeDataString(resetToken)}";

                EmailSender.SendPasswordResetEmail(matchedUser.Email, matchedUser.Name, resetLink);
            }

            return Ok(new { message = "If that email is registered, a reset link has been sent." });
        }

        [HttpPost]
        [Route("reset-password")]
        public IHttpActionResult ResetPassword([FromBody] ResetPasswordRequest model)
        {
            if (model == null || string.IsNullOrEmpty(model.Token) || string.IsNullOrEmpty(model.NewPassword))
            {
                return BadRequest("Token and new password are required.");
            }

            if (model.NewPassword.Length < 8)
            {
                return BadRequest("Password must be at least 8 characters.");
            }

            
            var matchedUser = _authRepo.GetUserByResetToken(model.Token);
            if (matchedUser == null)
            {
                return BadRequest("This reset link is invalid or has expired. Please request a new one.");
            }

            _authRepo.UpdatePassword(matchedUser.ID, model.NewPassword);
            _authRepo.ClearPasswordResetToken(matchedUser.ID);

            return Ok(new { message = "Your password has been reset successfully." });
        }

        private string GenerateSimpleToken()
        {
            byte[] timeBuffer = new byte[32];
            using (RNGCryptoServiceProvider rng = new RNGCryptoServiceProvider())
            {
                rng.GetBytes(timeBuffer);
            }

            return Convert.ToBase64String(timeBuffer);
        }

       
        private string GenerateUrlSafeToken()
        {
            byte[] buffer = new byte[32];
            using (RNGCryptoServiceProvider rng = new RNGCryptoServiceProvider())
            {
                rng.GetBytes(buffer);
            }

            return Convert.ToBase64String(buffer)
                .Replace("+", "-")
                .Replace("/", "_")
                .Replace("=", "");
        }
    }

    public class ForgotPasswordRequest
    {
        public string Email { get; set; }
    }

    public class ResetPasswordRequest
    {
        public string Token { get; set; }
        public string NewPassword { get; set; }
    }
}