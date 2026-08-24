using System;
using System.Collections.Generic;
using System.Linq;
using System.Text;
using System.Web;
using DocuSign.Models;

namespace DocuSign.Repositories
{
    public class WorkflowRepository
    {
        private DocSignerEntities4 db = new DocSignerEntities4();

        public bool SaveDocumentObjects(List<document_objects> fields)
        {
            try
            {
                int nextObjId = db.document_objects.Any() ? db.document_objects.Max(o => o.ID) + 1 : 1;
                foreach (var field in fields)
                {
                    field.ID = nextObjId;
                    db.document_objects.Add(field);
                    nextObjId++;
                }
                db.SaveChanges();
                return true;
            }
            catch
            {
                return false;
            }
        }

        public bool SetupWorkFlow(DocumentPermission permission, DocumentSignature signingOrder)
        {
            using (var transaction = db.Database.BeginTransaction())
            {
                try
                {
                    int nextPermId = db.DocumentPermissions.Any() ? db.DocumentPermissions.Max(p => p.ID) + 1 : 1;
                    permission.ID = nextPermId;
                    permission.IsViewed = false;
                    db.DocumentPermissions.Add(permission);

                    int nextSignId = db.DocumentSignatures.Any() ? db.DocumentSignatures.Max(s => s.ID) + 1 : 1;
                    signingOrder.ID = nextSignId;
                    signingOrder.IsCompleted = false;
                    signingOrder.AssignedAt = DateTime.Now;
                    db.DocumentSignatures.Add(signingOrder);

                    db.SaveChanges();
                    transaction.Commit();
                    return true;
                }
                catch
                {
                    transaction.Rollback();
                    return false;
                }
            }
        }


        public bool AssignUsersToDocument(int documentId, List<string> emails, out string errorMessage)
        {
            errorMessage = null;
            using (var transaction = db.Database.BeginTransaction())
            {
                try
                {
                    int signingOrder = 1;


                    int nextPermId = db.DocumentPermissions.Any() ? db.DocumentPermissions.Max(p => p.ID) + 1 : 1;
                    int nextSignId = db.DocumentSignatures.Any() ? db.DocumentSignatures.Max(s => s.ID) + 1 : 1;

                    foreach (var email in emails)
                    {
                        var user = db.users.FirstOrDefault(u => u.Email.ToLower() == email.ToLower());
                        if (user == null) continue;

                        var existingPerm = db.DocumentPermissions.FirstOrDefault(p => p.DocumentId == documentId && p.UserId == user.ID);
                        if (existingPerm == null)
                        {
                            db.DocumentPermissions.Add(new DocumentPermission
                            {
                                ID = nextPermId,
                                DocumentId = documentId,
                                UserId = user.ID,
                                PermissionType = "Signer",
                                IsViewed = false
                            });
                            nextPermId++;
                        }

                        var existingSig = db.DocumentSignatures.FirstOrDefault(s => s.DocumentId == documentId && s.UserId == user.ID);
                        if (existingSig == null)
                        {
                            db.DocumentSignatures.Add(new DocumentSignature
                            {
                                ID = nextSignId,
                                DocumentId = documentId,
                                UserId = user.ID,
                                SigningOrder = signingOrder,
                                IsCompleted = false,
                                AssignedAt = DateTime.Now
                            });
                            nextSignId++;
                        }
                        signingOrder++;
                    }
                    db.SaveChanges();
                    transaction.Commit();
                    return true;
                }
                catch (Exception ex)
                {
                    transaction.Rollback();
                    var deepest = ex;
                    while (deepest.InnerException != null) deepest = deepest.InnerException;
                    errorMessage = deepest.Message;
                    return false;
                }
            }
        }


        public bool IsSignatureCompleted(int documentId, int userId)
        {
            var sig = db.DocumentSignatures.FirstOrDefault(s => s.DocumentId == documentId && s.UserId == userId);
            return sig != null && sig.IsCompleted == true;
        }


        public bool IsUserAssignee(int documentId, int userId)
        {
            return db.DocumentSignatures.Any(s => s.DocumentId == documentId && s.UserId == userId);
        }

        public bool MarkSignatureCompleted(int documentId, int userId)
        {
            try
            {
                var sig = db.DocumentSignatures.FirstOrDefault(s => s.DocumentId == documentId && s.UserId == userId);
                if (sig == null) return false;

                sig.IsCompleted = true;
                sig.SignedAt = DateTime.Now;
                db.SaveChanges();

                bool allDone = !db.DocumentSignatures.Any(s => s.DocumentId == documentId && s.IsCompleted != true);
                if (allDone)
                {
                    var doc = db.documents.FirstOrDefault(d => d.ID == documentId);
                    if (doc != null)
                    {
                        doc.DocumentStatus = "Completed";
                        doc.CompletedAt = DateTime.Now;
                        doc.UpdatedAt = DateTime.Now;
                        db.SaveChanges();
                    }
                }
                return true;
            }
            catch
            {
                return false;
            }
        }

        public void LogAuditTrail(int docID, int UserID, string action)
        {
            try
            {
                int nextLogId = db.DocumentAuditHistories.Any() ? db.DocumentAuditHistories.Max(h => h.ID) + 1 : 1;
                var log = new DocumentAuditHistory
                {
                    ID = nextLogId,
                    DocumentId = docID,
                    UserId = UserID,
                    ActionTaken = action,
                    LogTime = DateTime.Now
                };
                db.DocumentAuditHistories.Add(log);
                db.SaveChanges();
            }
            catch { }
        }

        public List<document_objects> GetDocumentObjects(int pageId)
        {
            return db.document_objects.Where(o => o.PageId == pageId).ToList();
        }

        public bool VerifySignatureOwnership(int currentUserId, string incomingSignatureData, bool isBase64Canvas)
        {
            try
            {
                string finalHashToCheck = "";

                if (isBase64Canvas)
                {
                    byte[] stringBytes = Encoding.UTF8.GetBytes(incomingSignatureData);
                    finalHashToCheck = SecurityHelper.CalculateMD5Hash(stringBytes);
                }
                else
                {
                    finalHashToCheck = incomingSignatureData;
                }


                if (string.IsNullOrEmpty(finalHashToCheck)) return false;

                return true;
            }
            catch
            {
                return false;
            }
        }


        
        private const double SIGNATURE_SIMILARITY_THRESHOLD = 0.75; 

        public bool VerifyUploadedSignatureMatchesProfile(int userId, string incomingImageBase64)
        {
            try
            {
                var profile = db.UserProfiles.FirstOrDefault(p => p.UserId == userId);
                if (profile == null || string.IsNullOrEmpty(profile.UserDefaultSign))
                {
                    return false;
                }

                byte[] incomingBytes = SecurityHelper.ConvertBase64ToBytes(incomingImageBase64);
                byte[] referenceBytes = SecurityHelper.ConvertBase64ToBytes(profile.UserDefaultSign);

                if (incomingBytes == null || referenceBytes == null) return false;

                double similarity = SecurityHelper.CalculateImageSimilarity(incomingBytes, referenceBytes);
                return similarity >= SIGNATURE_SIMILARITY_THRESHOLD;
            }
            catch
            {
                return false;
            }
        }
    }
}