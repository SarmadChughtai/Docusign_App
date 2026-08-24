using System;
using System.Collections.Generic;
using System.Web.Http;
using DocuSign.Models;
using DocuSign.Repositories;
using System.Linq;
using System.IO;
using System.Web;
using System.Net.Http;
using System.Net;
using System.Net.Http.Headers;

namespace DocuSign.Controllers
{
    public class DocumentUploadRequest
    {
        public document DocumentData { get; set; }
        public List<document_pages> PagesList { get; set; }
    }

    public class SaveWorkflowRequest
    {
        public string Name { get; set; }
        public string Deadline { get; set; }
        public string Status { get; set; }
        public string BoxesJson { get; set; }
        public int SenderId { get; set; }
        public string PdfFileBase64 { get; set; }
    }

    public class UpdateStatusRequest
    {
        public string Name { get; set; }
        public string Status { get; set; }
    }

    public class SaveSignedBoxRequest
    {
        public int DocumentId { get; set; }
        public string BoxId { get; set; }
        public string SignedContentType { get; set; }
        public string SignedContentData { get; set; }
        public int SignedByUserId { get; set; }
        public string SignedByName { get; set; }
    }

    public class DeleteDocumentRequest
    {
        public int DocumentId { get; set; }
        public int RequesterId { get; set; }
    }

    [RoutePrefix("api/document")]
    public class DocumentController : ApiController
    {
        private DocumentRepository _docRepo = new DocumentRepository();

        [HttpPost]
        [Route("Upload")]
        public IHttpActionResult UploadDocument([FromBody] DocumentUploadRequest request)
        {
            if (request == null || request.DocumentData == null || request.PagesList == null || request.PagesList.Count == 0)
            {
                return BadRequest("Document data or pages are missing!");
            }
            if (!string.IsNullOrEmpty(request.DocumentData.Name) && request.DocumentData.Name.Length > 20)
            {
                return BadRequest("Document name is too long max 20 characters are allowed");
            }
            bool isSaved = _docRepo.CreateDocument(request.DocumentData, request.PagesList);
            if (!isSaved)
            {
                return InternalServerError();
            }
            return Ok(new { message = "Document all Pages are saved in database!" });
        }

        [HttpGet]
        [Route("user/{userId}")]
        public IHttpActionResult GetUserDocuments(int userId)
        {
            var docList = _docRepo.GetDocumentsByUserId(userId);

            var result = new List<object>();
            foreach (var doc in docList)
            {
                result.Add(new
                {
                    id = doc.ID,
                    name = doc.Name,
                    path = doc.FilePath,
                    status = doc.DocumentStatus,
                    totalPages = doc.TotalPages,
                    size = doc.FileSizeInKB,
                    date = doc.CreatedAt?.ToString("yyyy-MM-dd")
                });
            }
            return Ok(result);
        }

        [HttpGet]
        [Route("pages/{docId}")]
        public IHttpActionResult GetPages(int docId)
        {
            var pages = _docRepo.GetDocumentPages(docId);
            var result = new List<object>();

            foreach (var page in pages)
            {
                result.Add(new
                {
                    pageId = page.ID,
                    pageNo = page.PageNumber,
                    imageUrl = page.PaageImageUrl
                });
            }

            return Ok(result);
        }

        [HttpPost]
        [Route("save-workflow")]
        public IHttpActionResult SaveWorkflow([FromBody] SaveWorkflowRequest request)
        {
            if (request == null || string.IsNullOrEmpty(request.Name))
            {
                return BadRequest("Workflow data is missing!");
            }

            int? documentId = _docRepo.SaveWorkflowFromCanvas(request.Name, request.Deadline, request.Status, request.BoxesJson, out string errorMessage);
            if (documentId == null)
            {
                return Content(HttpStatusCode.InternalServerError, new { message = "Failed to save workflow: " + (errorMessage ?? "Unknown error") });
            }

            if (request.SenderId > 0)
            {
                _docRepo.SetSenderId(documentId.Value, request.SenderId);
            }

            if (!string.IsNullOrEmpty(request.PdfFileBase64))
            {
                try
                {
                    byte[] fileBytes = SecurityHelper.ConvertBase64ToBytes(request.PdfFileBase64);
                    if (fileBytes != null && fileBytes.Length > 0)
                    {
                        string folder = HttpContext.Current.Server.MapPath("~/App_Data/Uploads");
                        if (!Directory.Exists(folder))
                        {
                            Directory.CreateDirectory(folder);
                        }
                        string filePath = Path.Combine(folder, $"{documentId.Value}.pdf");
                        File.WriteAllBytes(filePath, fileBytes);
                    }
                }
                catch (Exception ex)
                {
                    System.Diagnostics.Debug.WriteLine("PDF Write Error: " + ex.Message);
                }
            }

            return Ok(new { message = "Workflow saved successfully!", documentId = documentId.Value });
        }

        [HttpPost]
        [Route("update-status")]
        public IHttpActionResult UpdateStatus([FromBody] UpdateStatusRequest request)
        {
            if (request == null || string.IsNullOrEmpty(request.Name))
            {
                return BadRequest("Missing document name!");
            }

            bool isUpdated = _docRepo.UpdateDocumentStatus(request.Name, request.Status);
            if (!isUpdated)
            {
                return InternalServerError();
            }
            return Ok(new { message = "Status updated successfully!" });
        }

        [HttpGet]
        [Route("dashboard/{userId}")]
        public IHttpActionResult GetDashboard(int userId)
        {
            var result = _docRepo.GetDashboardDocuments(userId);
            return Ok(result);
        }

        [HttpPost]
        [Route("save-signed-box")]
        public IHttpActionResult SaveSignedBox([FromBody] SaveSignedBoxRequest request)
        {
            if (request == null || request.DocumentId <= 0 || string.IsNullOrEmpty(request.BoxId) || string.IsNullOrEmpty(request.SignedContentData))
            {
                return BadRequest("Missing document, box id, or signature content.");
            }

            bool saved = _docRepo.SaveSignedBoxContent(
                request.DocumentId,
                request.BoxId,
                request.SignedContentType,
                request.SignedContentData,
                request.SignedByUserId,
                request.SignedByName);

            if (!saved)
            {
                return InternalServerError();
            }

            return Ok(new { message = "Signature content saved for final document." });
        }

        // FIXED: Supports both HTTP DELETE (/api/document/{id}) AND HTTP POST (/api/document/delete)
        [HttpDelete]
        [Route("{docId}")]
        public IHttpActionResult DeleteDocumentById(int docId)
        {
            return ExecuteDelete(docId, 0);
        }

        [HttpPost]
        [Route("delete")]
        public IHttpActionResult DeleteDocumentPost([FromBody] DeleteDocumentRequest request)
        {
            if (request == null || request.DocumentId <= 0)
            {
                return BadRequest("Invalid DocumentId.");
            }
            return ExecuteDelete(request.DocumentId, request.RequesterId);
        }

        private IHttpActionResult ExecuteDelete(int docId, int requesterId)
        {
            try
            {
                // Delete physical disk file if exists
                string filePath = HttpContext.Current.Server.MapPath($"~/App_Data/Uploads/{docId}.pdf");
                if (File.Exists(filePath))
                {
                    File.Delete(filePath);
                }

                _docRepo.DeleteDocument(docId, requesterId, out string errorMessage);
                return Ok(new { message = "Document deleted successfully." });
            }
            catch (Exception ex)
            {
                return Content(HttpStatusCode.InternalServerError, new { message = "Failed to delete: " + ex.Message });
            }
        }

        [HttpGet]
        [Route("{docId}/download")]
        public HttpResponseMessage DownloadDocument(int docId)
        {
            try
            {
                string filePath = HttpContext.Current.Server.MapPath($"~/App_Data/Uploads/{docId}.pdf");
                if (!File.Exists(filePath))
                {
                    return Request.CreateResponse(HttpStatusCode.NotFound, new { message = "This file was created before physical storage was enabled." });
                }

                byte[] fileBytes = File.ReadAllBytes(filePath);
                HttpResponseMessage response = new HttpResponseMessage(HttpStatusCode.OK);
                response.Content = new ByteArrayContent(fileBytes);
                response.Content.Headers.ContentType = new MediaTypeHeaderValue("application/pdf");
                response.Content.Headers.ContentDisposition = new ContentDispositionHeaderValue("attachment")
                {
                    FileName = $"document_{docId}.pdf"
                };
                return response;
            }
            catch (Exception ex)
            {
                return Request.CreateErrorResponse(HttpStatusCode.InternalServerError, ex.Message);
            }
        }

        [HttpGet]
        [Route("final/{docId}")]
        public IHttpActionResult GetFinalDocument(int docId)
        {
            var doc = _docRepo.GetDocumentById(docId);
            if (doc == null)
            {
                return NotFound();
            }

            string rawBoxes = doc.BoxesJson;
            if (!string.IsNullOrEmpty(rawBoxes) && rawBoxes.StartsWith("\""))
            {
                try { rawBoxes = Newtonsoft.Json.JsonConvert.DeserializeObject<string>(rawBoxes); } catch { }
            }

            return Ok(new
            {
                id = doc.ID,
                name = doc.Name,
                status = doc.DocumentStatus,
                senderId = doc.SenderId,
                deadline = doc.Deadline.HasValue ? doc.Deadline.Value.ToString("yyyy-MM-dd") : null,
                completedAt = doc.CompletedAt.HasValue ? doc.CompletedAt.Value.ToString("yyyy-MM-dd HH:mm:ss") : null,
                boxesJson = rawBoxes
            });
        }
    }
}