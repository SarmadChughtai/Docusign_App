using System;
using System.Web.Http;
using DocuSign.Models;
using DocuSign.Repositories;
using DocuSign;

namespace DocSigner.Controllers
{
    [RoutePrefix("api/profile")]
    public class ProfileController : ApiController
    {
        private ProfileRepository _profileRepo = new ProfileRepository();


        [HttpGet]
        [Route("get/{userId}")]
        public IHttpActionResult GetProfile(int userId)
        {
            var profile = _profileRepo.GetProfileByUserId(userId);
            if (profile == null)
            {
                return NotFound();
            }
            return Ok(new
            {
                id = profile.ID,
                userId = profile.UserId,
                name = profile.Name,
                phone = profile.PhoneNumber,
                company = profile.CompanyName,
                designation = profile.Designation,
                signature = profile.UserDefaultSign
            });
        }


        [HttpPost]
        [Route("save")]
        public IHttpActionResult SaveProfile([FromBody] UserProfile model)
        {
            if (model == null || model.UserId <= 0)
            {
                return BadRequest("Invalid profile data or UserId is missing .");
            }

            bool isSaved = _profileRepo.SaveOrUpdateProfile(model, out string errorMessage);
            if (!isSaved)
            {

                return Content(System.Net.HttpStatusCode.InternalServerError, new { message = "Failed to save profile: " + (errorMessage ?? "Unknown error") });
            }

            return Ok(new { message = "Profile successfully save/update !" });
        }
    }
}