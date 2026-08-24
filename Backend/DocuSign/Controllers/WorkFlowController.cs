using System;
using System.Collections.Generic;
using System.Linq;
using System.Web;
using System.Web.Http;
using DocuSign.Models;
using DocuSign.Repositories;

namespace DocuSign.Controllers
{
    public class WorkFlowSetupRequest
    {
        public DocumentPermission PermissionData { get; set; }
        public DocumentSignature SigningData { get; set; }
    }

    public class AssignUsersRequest
    {
        public int DocumentId { get; set; }
        public List<string> Emails { get; set; }
    }

    public class CompleteSignatureRequest
    {
        public int DocumentId { get; set; }
        public int UserId { get; set; }
    }

    public class VerifySignatureRequest
    {
        public int UserId { get; set; }
        public int DocumentId { get; set; }
        public string ImageBase64 { get; set; }
    }

    [RoutePrefix("api/workflow")]
    public class WorkFlowController : ApiController
    {
        private WorkflowRepository _wfRepo = new WorkflowRepository();

        [HttpPost]
        [Route("save-fields")]
        public IHttpActionResult SaveFields([FromBody] List<document_objects> fields)
        {
            if (fields == null || fields.Count == 0)
            {
                return BadRequest("Field Data is Empty");
            }

            int userId = fields[0].AssignedUserId ?? 0;
            string incomingData = fields[0].ContentData;

            if (fields[0].ObjType == "SignatureBox" && !string.IsNullOrEmpty(incomingData))
            {
                bool isCanvasString = incomingData.Length > 200 || incomingData.Contains("base64");

                bool isVerified = _wfRepo.VerifySignatureOwnership(userId, incomingData, isCanvasString);

                if (!isVerified)
                {
                    return BadRequest("Security Exception: Signature verification failed. Content mismatch or unauthorized usage detected!");
                }
            }

            bool success = _wfRepo.SaveDocumentObjects(fields);
            if (!success)
            {
                return InternalServerError(new Exception("Database injection failed during object coordination."));
            }

            int docId = fields[0].PageId ?? 0;
            _wfRepo.LogAuditTrail(docId, userId, "Secure Checked Signature Placed");

            return Ok(new { message = "Signature verified securely using MD5/Base64 digital fingerprinting, and saved successfully!" });
        }

        [HttpPost]
        [Route("setup")]
        public IHttpActionResult SetupWorkflow([FromBody] WorkFlowSetupRequest request)
        {
            if (request == null || request.PermissionData == null || request.SigningData == null)
            {
                return BadRequest("Workflow details are incomplete.");
            }

            bool success = _wfRepo.SetupWorkFlow(request.PermissionData, request.SigningData);
            if (!success)
            {
                return InternalServerError(new Exception("Workflow database is fail."));
            }

            int docId = request.PermissionData.DocumentId ?? 0;
            int userId = request.PermissionData.UserId ?? 0;
            _wfRepo.LogAuditTrail(docId, userId, "Signer assigned to workflow");

            return Ok(new { message = "Document permissions and workflow are successfully created!" });
        }

        [HttpGet]
        [Route("fields/{pageId}")]
        public IHttpActionResult GetFields(int pageId)
        {
            var fields = _wfRepo.GetDocumentObjects(pageId);
            return Ok(fields);
        }

        [HttpPost]
        [Route("assign")]
        public IHttpActionResult AssignUsers([FromBody] AssignUsersRequest request)
        {
            if (request == null || request.Emails == null || request.Emails.Count == 0)
            {
                return BadRequest("Assignment data missing.");
            }

            bool success = _wfRepo.AssignUsersToDocument(request.DocumentId, request.Emails, out string errorMessage);
            if (!success)
            {
                return Content(System.Net.HttpStatusCode.InternalServerError, new { message = "Failed to assign signers: " + (errorMessage ?? "Unknown error") });
            }

            return Ok(new { message = "Users assigned successfully!" });
        }

       
        [HttpPost]
        [Route("verify-signature")]
        public IHttpActionResult VerifySignatureImage([FromBody] VerifySignatureRequest request)
        {
            if (request == null || request.UserId <= 0 || string.IsNullOrEmpty(request.ImageBase64))
            {
                return BadRequest("Signature image or user missing.");
            }

            bool isMatch = _wfRepo.VerifyUploadedSignatureMatchesProfile(request.UserId, request.ImageBase64);

            if (!isMatch)
            {
                _wfRepo.LogAuditTrail(request.DocumentId, request.UserId, "⚠️ Uploaded signature image did NOT match registered signature — rejected");
                return Ok(new { verified = false, message = "This is not your signature." });
            }

            _wfRepo.LogAuditTrail(request.DocumentId, request.UserId, "Signature image verified and matched registered signature");
            return Ok(new { verified = true, message = "Signature verified." });
        }

        
        [HttpGet]
        [Route("signer-status/{documentId}/{userId}")]
        public IHttpActionResult GetSignerStatus(int documentId, int userId)
        {
            
            bool isAssignee = _wfRepo.IsUserAssignee(documentId, userId);
            bool isCompleted = isAssignee && _wfRepo.IsSignatureCompleted(documentId, userId);
            return Ok(new { completed = isCompleted, isAssignee = isAssignee });
        }

        [HttpPost]
        [Route("complete")]
        public IHttpActionResult CompleteSignature([FromBody] CompleteSignatureRequest request)
        {
            if (request == null || request.DocumentId <= 0 || request.UserId <= 0)
            {
                return BadRequest("Document or user missing.");
            }

            bool success = _wfRepo.MarkSignatureCompleted(request.DocumentId, request.UserId);
            if (!success)
            {
                return InternalServerError();
            }

            _wfRepo.LogAuditTrail(request.DocumentId, request.UserId, "Signer completed signature");

            return Ok(new { message = "Signature marked completed!" });
        }
    }
}