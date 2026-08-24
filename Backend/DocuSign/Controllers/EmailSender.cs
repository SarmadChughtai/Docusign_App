using System;
using System.Configuration;
using MailKit.Net.Smtp;
using MailKit.Security;
using MimeKit;

namespace DocuSign.Controllers
{
    
    public static class EmailSender
    {
        public static void SendPasswordResetEmail(string toEmail, string toName, string resetLink)
        {
            string smtpHost = ConfigurationManager.AppSettings["SmtpHost"];
            int smtpPort = int.Parse(ConfigurationManager.AppSettings["SmtpPort"]);
            string smtpUser = ConfigurationManager.AppSettings["SmtpUsername"];
            string smtpPass = ConfigurationManager.AppSettings["SmtpPassword"];
            string fromEmail = ConfigurationManager.AppSettings["SmtpFromEmail"];
            bool enableSsl = bool.Parse(ConfigurationManager.AppSettings["SmtpEnableSsl"] ?? "true");

            string subject = "Reset your DocSigner password";
            string body = $@"
                <div style='font-family: Segoe UI, Arial, sans-serif; max-width: 480px; margin: 0 auto;'>
                    <h2 style='color:#111;'>Reset your password</h2>
                    <p style='color:#444;'>Hi {WebSafe(toName)},</p>
                    <p style='color:#444;'>We got a request to reset the password for your DocSigner account. Click the button below to choose a new one. This link expires in 30 minutes.</p>
                    <p style='margin: 25px 0;'>
                        <a href='{resetLink}' style='background:#007bff;color:white;padding:12px 24px;border-radius:4px;text-decoration:none;font-weight:bold;'>Reset Password</a>
                    </p>
                    <p style='color:#888; font-size:12px;'>If you didn't request this, you can safely ignore this email — your password won't change.</p>
                    <p style='color:#888; font-size:12px;'>If the button doesn't work, copy and paste this link into your browser:<br>{resetLink}</p>
                </div>";

            var message = new MimeMessage();
            message.From.Add(new MailboxAddress("DocSigner", fromEmail));
            message.To.Add(new MailboxAddress(toName, toEmail));
            message.Subject = subject;

            var bodyBuilder = new BodyBuilder { HtmlBody = body };
            message.Body = bodyBuilder.ToMessageBody();

            using (var client = new SmtpClient())
            {
                
                var socketOptions = smtpPort == 465
                    ? SecureSocketOptions.SslOnConnect
                    : (enableSsl ? SecureSocketOptions.StartTls : SecureSocketOptions.None);

                client.Connect(smtpHost, smtpPort, socketOptions);
                client.Authenticate(smtpUser, smtpPass);
                client.Send(message);
                client.Disconnect(true);
            }
        }

        private static string WebSafe(string input)
        {
            if (string.IsNullOrEmpty(input)) return "there";
            return input.Replace("<", "&lt;").Replace(">", "&gt;");
        }
    }
}