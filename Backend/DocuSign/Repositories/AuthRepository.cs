using System;
using DocuSign.Models;
using System.Linq;
using System.Collections.Generic;
using DocuSign;
using Microsoft.EntityFrameworkCore.Migrations.Operations;


namespace DocuSign.Repositories
{
    public class AuthRepository
    {
        private DocSignerEntities4 db = new DocSignerEntities4();
        public bool IsEmailRegistered(String Email)
        {
            return db.users.Any(u => u.Email.ToLower() == Email.ToLower());
        }


        public int RegisterUser(string Email, string Name, string rawPassword)
        {
            try
            {
                int nextId = db.users.Any() ? db.users.Max(u => u.ID) + 1 : 1; ;
                user newUser = new user
                {
                    ID = nextId,
                    Email = Email,
                    Name = Name,
                    Password = SecurityHelper.HashPassword(rawPassword),
                    IsActive = true,
                };
                db.users.Add(newUser);
                db.SaveChanges();
                return newUser.ID;


            }
            catch
            {
                return 0;
            }
        }
        public user ValidateUser(string email, string rawPassword)
        {
            {
                string encryptedPassword = SecurityHelper.HashPassword(rawPassword);
                return db.users.FirstOrDefault(u => u.Email.ToLower() == email.ToLower() && u.Password == encryptedPassword);

            }

        }

        // 🚀 NEW: Used by Google sign-in (OAuthController). If a user
        // with this email already exists — even one who originally signed up
        // with a plain password — we just log them into that SAME account
        // (matching by email links the two). If nobody has this email yet, we
        // create a brand-new account. OAuth accounts get a random, unusable
        // password (they never type one) so we don't need any schema change —
        // it just reuses the existing password column and RegisterUser() flow.
        public user GetOrCreateOAuthUser(string email, string name, out bool isNewUser)
        {
            isNewUser = false;
            var existing = db.users.FirstOrDefault(u => u.Email.ToLower() == email.ToLower());
            if (existing != null)
            {
                return existing;
            }

            isNewUser = true;
            string randomUnusablePassword = Guid.NewGuid().ToString("N") + Guid.NewGuid().ToString("N");
            int newUserId = RegisterUser(email, name, randomUnusablePassword);
            if (newUserId <= 0)
            {
                return null;
            }

            return db.users.FirstOrDefault(u => u.ID == newUserId);
        }
        public void logLoginHistory(int userID)
        {
            try
            {
                int nextHistoryId = db.UserLoginHistories.Any() ? db.UserLoginHistories.Max(h => h.ID) + 1 : 1;
                UserLoginHistory history = new UserLoginHistory()
                {
                    ID = nextHistoryId,
                    UserId = userID,
                    LoginTime = DateTime.Now,
                    Status = "Success"
                };
                db.UserLoginHistories.Add(history);
                db.SaveChanges();
            }
            catch
            {
            }

        }


        public List<user> GetAllUsers()
        {
            return db.users.Where(u => u.IsActive == true).ToList();
        }

        // ── Password reset methods ──────────────────────────────────────
        // These 5 methods support the "forgot password" flow: find the
        // user, save a temporary token on their record, look them up again
        // by that token when they click the email link, then update their
        // password and clear the token so it can't be reused.

        public user GetUserByEmail(string email)
        {
            return db.users.FirstOrDefault(u => u.Email.ToLower() == email.ToLower());
        }

        public void SavePasswordResetToken(int userId, string token, DateTime expiry)
        {
            var matchedUser = db.users.FirstOrDefault(u => u.ID == userId);
            if (matchedUser == null) return;

            matchedUser.PasswordResetToken = token;
            matchedUser.PasswordResetTokenExpiry = expiry;
            db.SaveChanges();
        }

        // Only returns a user if the token matches AND hasn't expired yet.
        // This is what stops someone from using an old/expired reset link.
        public user GetUserByResetToken(string token)
        {
            return db.users.FirstOrDefault(u =>
                u.PasswordResetToken == token &&
                u.PasswordResetTokenExpiry != null &&
                u.PasswordResetTokenExpiry > DateTime.Now);
        }

        public void UpdatePassword(int userId, string newRawPassword)
        {
            var matchedUser = db.users.FirstOrDefault(u => u.ID == userId);
            if (matchedUser == null) return;

            matchedUser.Password = SecurityHelper.HashPassword(newRawPassword);
            db.SaveChanges();
        }

        // Called right after a successful reset, so the same link can't be
        // used a second time.
        public void ClearPasswordResetToken(int userId)
        {
            var matchedUser = db.users.FirstOrDefault(u => u.ID == userId);
            if (matchedUser == null) return;

            matchedUser.PasswordResetToken = null;
            matchedUser.PasswordResetTokenExpiry = null;
            db.SaveChanges();
        }

    }
}