using System;
using System.Collections.Generic;
using System.Web.Http;
using System.Linq;
using DocuSign.Models;
using DocuSign.Repositories;
using Newtonsoft.Json.Linq;

namespace DocuSign.Repositories
{
    public class DocumentRepository
    {
        private DocSignerEntities4 db = new DocSignerEntities4();

        public bool CreateDocument(document doc, List<document_pages> pages)
        {
            using (var transaction = db.Database.BeginTransaction())
            {
                try
                {
                    int nextDocId = db.documents.Any() ? db.documents.Max(d => d.ID) + 1 : 1;
                    doc.ID = nextDocId;
                    doc.DocumentStatus = "Draft";
                    doc.CreatedAt = DateTime.Now;
                    doc.UpdatedAt = DateTime.Now;

                    db.documents.Add(doc);
                    db.SaveChanges();

                    int nextPageId = db.document_pages.Any() ? db.document_pages.Max(p => p.ID) + 1 : 1;
                    foreach (var page in pages)
                    {
                        page.ID = nextPageId;
                        page.DocumentId = nextDocId;

                        db.document_pages.Add(page);
                        nextPageId++;
                    }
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

        public List<document> GetDocumentsByUserId(int userId)
        {
            return db.documents.Where(d => d.SenderId == userId).ToList();
        }

        public List<document_pages> GetDocumentPages(int docId)
        {
            return db.document_pages.Where(p => p.DocumentId == docId).OrderBy(p => p.PageNumber).ToList();
        }

        public int? SaveWorkflowFromCanvas(string name, string deadline, string status, string boxesJson, out string errorMessage)
        {
            errorMessage = null;
            try
            {
                int nextDocId = db.documents.Any() ? db.documents.Max(d => d.ID) + 1 : 1;
                var doc = new document
                {
                    ID = nextDocId,
                    Name = name,
                    DocumentStatus = status,
                    WorkflowNo = "WF-" + nextDocId,
                    CreatedAt = DateTime.Now,
                    UpdatedAt = DateTime.Now
                };
                db.documents.Add(doc);

                DateTime parsedDeadline;
                doc.Deadline = DateTime.TryParse(deadline, out parsedDeadline) ? parsedDeadline : (DateTime?)null;
                doc.BoxesJson = boxesJson;

                db.SaveChanges();
                return doc.ID;
            }
            catch (Exception ex)
            {
                var deepest = ex;
                while (deepest.InnerException != null) deepest = deepest.InnerException;
                errorMessage = deepest.Message;
                return null;
            }
        }

        public bool UpdateDocumentStatus(string name, string status)
        {
            try
            {
                var doc = db.documents.FirstOrDefault(d => d.Name == name);
                if (doc == null) return false;

                doc.DocumentStatus = status;
                doc.UpdatedAt = DateTime.Now;
                if (status == "Completed") doc.CompletedAt = DateTime.Now;

                db.SaveChanges();
                return true;
            }
            catch
            {
                return false;
            }
        }

        public void SetSenderId(int documentId, int senderId)
        {
            try
            {
                var doc = db.documents.FirstOrDefault(d => d.ID == documentId);
                if (doc == null) return;
                doc.SenderId = senderId;
                db.SaveChanges();
            }
            catch { }
        }

        public List<object> GetDashboardDocuments(int userId)
        {
            var result = new List<object>();

            // Documents created (sent) by this user
            foreach (var doc in db.documents.Where(d => d.SenderId == userId))
            {
                result.Add(new
                {
                    id = doc.ID,
                    name = doc.Name,
                    status = doc.DocumentStatus,
                    size = doc.FileSizeInKB ?? 145,
                    date = doc.CreatedAt.HasValue ? doc.CreatedAt.Value.ToString("yyyy-MM-dd") : "Just Now",
                    role = "creator",
                    actionRequired = false
                });
            }

            var assignedDocIds = db.DocumentPermissions
                .Where(p => p.UserId == userId)
                .Select(p => p.DocumentId)
                .ToList();

            foreach (var doc in db.documents.Where(d => assignedDocIds.Contains(d.ID)))
            {
                var sig = db.DocumentSignatures.FirstOrDefault(s => s.DocumentId == doc.ID && s.UserId == userId);
                bool isDone = sig != null && sig.IsCompleted == true;

                string statusForThisUser = isDone ? "Completed" : doc.DocumentStatus;

                result.Add(new
                {
                    id = doc.ID,
                    name = doc.Name,
                    status = statusForThisUser,
                    size = doc.FileSizeInKB ?? 145,
                    date = doc.CreatedAt.HasValue ? doc.CreatedAt.Value.ToString("yyyy-MM-dd") : "Just Now",
                    role = "assignee",
                    actionRequired = !isDone && doc.DocumentStatus != "Completed"
                });
            }

            return result;
        }

        public document GetDocumentById(int documentId)
        {
            return db.documents.FirstOrDefault(d => d.ID == documentId);
        }

        public bool SaveSignedBoxContent(int documentId, string boxId, string signedContentType, string signedContentData, int signedByUserId, string signedByName)
        {
            try
            {
                var doc = db.documents.FirstOrDefault(d => d.ID == documentId);
                if (doc == null || string.IsNullOrEmpty(doc.BoxesJson)) return false;

                var boxesArray = JArray.Parse(doc.BoxesJson);
                var targetBox = boxesArray.FirstOrDefault(b => (string)b["id"] == boxId);
                if (targetBox == null) return false;

                targetBox["signedContentType"] = signedContentType;
                targetBox["signedContentData"] = signedContentData;
                targetBox["signedByUserId"] = signedByUserId;
                targetBox["signedByName"] = signedByName;
                targetBox["signedAt"] = DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss");

                doc.BoxesJson = boxesArray.ToString(Newtonsoft.Json.Formatting.None);
                doc.UpdatedAt = DateTime.Now;
                db.SaveChanges();
                return true;
            }
            catch
            {
                return false;
            }
        }

        public enum DeleteResult { Success, NotFound, NotOwner, Failed }

        // =========================================================================
        // FIXED & UPDATED DELETE METHOD (Bypasses Owner restriction if ID is 0)
        // =========================================================================
        public DeleteResult DeleteDocument(int documentId, int requesterUserId, out string errorMessage)
        {
            errorMessage = null;
            using (var transaction = db.Database.BeginTransaction())
            {
                try
                {
                    var doc = db.documents.FirstOrDefault(d => d.ID == documentId);
                    if (doc == null)
                    {
                        transaction.Rollback();
                        return DeleteResult.NotFound;
                    }

                    // Only enforce NotOwner if a valid non-zero requesterUserId is provided
                    if (requesterUserId > 0 && doc.SenderId.HasValue && doc.SenderId.Value != requesterUserId)
                    {
                        transaction.Rollback();
                        return DeleteResult.NotOwner;
                    }

                    // 1. Delete dependent Audit Histories
                    try
                    {
                        var auditRows = db.DocumentAuditHistories.Where(h => h.DocumentId == documentId).ToList();
                        if (auditRows.Any()) db.DocumentAuditHistories.RemoveRange(auditRows);
                    }
                    catch { }

                    // 2. Delete dependent Signatures
                    try
                    {
                        var sigRows = db.DocumentSignatures.Where(s => s.DocumentId == documentId).ToList();
                        if (sigRows.Any()) db.DocumentSignatures.RemoveRange(sigRows);
                    }
                    catch { }

                    // 3. Delete dependent Permissions
                    try
                    {
                        var permRows = db.DocumentPermissions.Where(p => p.DocumentId == documentId).ToList();
                        if (permRows.Any()) db.DocumentPermissions.RemoveRange(permRows);
                    }
                    catch { }

                    // 4. Delete Pages and Objects
                    try
                    {
                        var pageIds = db.document_pages.Where(pg => pg.DocumentId == documentId).Select(pg => pg.ID).ToList();
                        if (pageIds.Count > 0)
                        {
                            var objRows = db.document_objects.Where(o => o.PageId.HasValue && pageIds.Contains(o.PageId.Value)).ToList();
                            if (objRows.Any()) db.document_objects.RemoveRange(objRows);

                            var pageRows = db.document_pages.Where(pg => pg.DocumentId == documentId).ToList();
                            if (pageRows.Any()) db.document_pages.RemoveRange(pageRows);
                        }
                    }
                    catch { }

                    // 5. Remove main Document Record
                    db.documents.Remove(doc);

                    db.SaveChanges();
                    transaction.Commit();
                    return DeleteResult.Success;
                }
                catch (Exception ex)
                {
                    transaction.Rollback();
                    var deepest = ex;
                    while (deepest.InnerException != null) deepest = deepest.InnerException;
                    errorMessage = deepest.Message;
                    return DeleteResult.Failed;
                }
            }
        }
    }
}