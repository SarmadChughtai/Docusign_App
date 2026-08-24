using System;
using System.Collections.Generic;
using System.Linq;
using System.Text;
using System.Web;
using System.Data.Entity.Validation;
using DocuSign.Models;

namespace DocuSign.Repositories
{
    public class ProfileRepository
    {
        private DocSignerEntities4 db = new DocSignerEntities4();
        public UserProfile GetProfileByUserId(int userId)
        {
            return db.UserProfiles.FirstOrDefault(p => p.UserId == userId);
        }

        // 🚀 CHANGED: now also returns the real exception message via out param.
        // The previous bare "catch { return false; }" was hiding the actual SQL/DB
        // error (almost certainly a truncation error because UserDefaultSign is
        // storing a large base64 image string) — this made it impossible to know
        // WHY the signature never made it into the database.
        public bool SaveOrUpdateProfile(UserProfile model, out string errorMessage)
        {
            errorMessage = null;
            try
            {
                var existingProfile = db.UserProfiles.FirstOrDefault(p => p.UserId == model.UserId);
                if (existingProfile == null)
                {
                    int nextId = db.UserProfiles.Any() ? db.UserProfiles.Max(p => p.ID) + 1 : 1;
                    model.ID = nextId;
                    db.UserProfiles.Add(model);
                }
                else
                {
                    existingProfile.Name = model.Name;
                    existingProfile.PhoneNumber = model.PhoneNumber;
                    existingProfile.CompanyName = model.CompanyName;
                    existingProfile.Designation = model.Designation;
                    existingProfile.UserDefaultSign = model.UserDefaultSign;
                }
                db.SaveChanges();
                return true;

            }
            catch (DbEntityValidationException dbEx)
            {
               
                var sb = new StringBuilder();
                foreach (var entityErr in dbEx.EntityValidationErrors)
                {
                    foreach (var fieldErr in entityErr.ValidationErrors)
                    {
                        sb.Append($"[{fieldErr.PropertyName}] {fieldErr.ErrorMessage}  ");
                    }
                }
                errorMessage = sb.ToString();
                return false;
            }
            catch (Exception ex)
            {
                var deepest = ex;
                while (deepest.InnerException != null) deepest = deepest.InnerException;
                errorMessage = deepest.Message;
                return false;
            }

        }


    }
}