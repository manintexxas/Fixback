package smtp

import (
	"context"
	"crypto/tls"
	"errors"
	"fmt"
	"io"
	"mime/multipart"
	"net"
	"net/mail"
	"net/smtp"
	"net/textproto"
	"strconv"
	"strings"
	"time"

	appauth "FB/internal/application/auth"
	domainotp "FB/internal/domain/otp"
)

type Config struct {
	Host     string
	Port     int
	Username string
	Password string
	From     string
	TLSMode  string
	Timeout  time.Duration
	Expiry   time.Duration
}

type Sender struct {
	config      Config
	fromAddress string
}

type DeliveryError struct {
	StatusCode int
	Operation  string
	Cause      error
}

func (e *DeliveryError) Error() string {
	if e.Cause != nil {
		return fmt.Sprintf("SMTP %s failed: %v", e.Operation, e.Cause)
	}
	return fmt.Sprintf("SMTP %s rejected with status %d", e.Operation, e.StatusCode)
}

func (e *DeliveryError) Unwrap() error { return e.Cause }

func (e *DeliveryError) Temporary() bool {
	if e.StatusCode != 0 {
		return e.StatusCode >= 400 && e.StatusCode < 500
	}
	if e.Cause == nil {
		return false
	}
	var networkError net.Error
	if errors.As(e.Cause, &networkError) {
		return true
	}
	return errors.Is(e.Cause, io.EOF) ||
		errors.Is(e.Cause, io.ErrUnexpectedEOF) ||
		errors.Is(e.Cause, context.DeadlineExceeded)
}

func NewSender(config Config) (*Sender, error) {
	if strings.TrimSpace(config.Host) == "" || config.Port < 1 || config.Port > 65535 {
		return nil, errors.New("SMTP host and port are required")
	}
	if config.Timeout <= 0 || config.Expiry <= 0 {
		return nil, errors.New("SMTP timeout and OTP expiry must be positive")
	}
	switch config.TLSMode {
	case "starttls", "implicit", "none":
	default:
		return nil, errors.New("SMTP TLS mode is invalid")
	}
	if config.TLSMode == "none" && config.Username != "" {
		return nil, errors.New("SMTP authentication requires TLS")
	}
	from, err := mail.ParseAddress(config.From)
	if err != nil || from.Address != config.From {
		return nil, errors.New("SMTP sender address is invalid")
	}
	if config.Username != "" && config.Password == "" {
		return nil, errors.New("SMTP password is required when username is configured")
	}
	return &Sender{config: config, fromAddress: from.Address}, nil
}

var _ appauth.OTPEmailSender = (*Sender)(nil)

func (s *Sender) SendOTP(ctx context.Context, recipient string, purpose domainotp.Purpose, code string) error {
	if s == nil {
		return errors.New("SMTP sender is unavailable")
	}
	if err := ctx.Err(); err != nil {
		return err
	}
	to, err := mail.ParseAddress(recipient)
	if err != nil || to.Address != recipient || strings.ContainsAny(recipient, "\r\n") {
		return errors.New("OTP recipient address is invalid")
	}
	if len(code) != 6 {
		return errors.New("OTP delivery code is invalid")
	}
	for _, ch := range code {
		if ch < '0' || ch > '9' {
			return errors.New("OTP delivery code is invalid")
		}
	}

	hostPort := net.JoinHostPort(s.config.Host, strconv.Itoa(s.config.Port))
	dialer := net.Dialer{Timeout: s.config.Timeout}
	connection, err := dialer.DialContext(ctx, "tcp", hostPort)
	if err != nil {
		return &DeliveryError{Operation: "connect", Cause: err}
	}
	stopClose := context.AfterFunc(ctx, func() { _ = connection.Close() })
	defer func() {
		stopClose()
		_ = connection.Close()
	}()

	tlsConfig := &tls.Config{
		ServerName: s.config.Host,
		MinVersion: tls.VersionTLS12,
	}
	if s.config.TLSMode == "implicit" {
		tlsConnection := tls.Client(connection, tlsConfig)
		if err := tlsConnection.HandshakeContext(ctx); err != nil {
			return &DeliveryError{Operation: "TLS handshake", Cause: err}
		}
		connection = tlsConnection
	}

	if deadline, ok := ctx.Deadline(); ok {
		_ = connection.SetDeadline(deadline)
	}

	client, err := smtp.NewClient(connection, s.config.Host)
	if err != nil {
		return smtpCommandError("SMTP greeting", err)
	}
	defer func() { _ = client.Close() }()

	if s.config.TLSMode == "starttls" {
		supported, _ := client.Extension("STARTTLS")
		if !supported {
			return &DeliveryError{Operation: "STARTTLS", Cause: errors.New("server does not advertise STARTTLS")}
		}
		if err := client.StartTLS(tlsConfig); err != nil {
			return smtpCommandError("STARTTLS", err)
		}
	}
	if ctx.Err() != nil {
		return ctx.Err()
	}

	if s.config.Username != "" {
		auth := smtp.PlainAuth("", s.config.Username, s.config.Password, s.config.Host)
		if err := client.Auth(auth); err != nil {
			return smtpCommandError("authentication", err)
		}
	}

	subject := "Your FIXBACK verification code"
	purposeText := "verify your email address"
	if purpose == domainotp.PurposeAccountRecovery {
		subject = "Your FIXBACK account recovery code"
		purposeText = "recover your FIXBACK account"
	} else if purpose != domainotp.PurposeRegistration {
		return errors.New("OTP purpose is invalid")
	}

	expiryText := s.config.Expiry.Round(time.Second).String()
	plainBody := fmt.Sprintf(
		"FIXBACK\r\n\r\n"+
			"Your verification code is: %s\r\n\r\n"+
			"Use this code to %s. It expires in %s.\r\n"+
			"Do not share this code with anyone.\r\n\r\n"+
			"If you did not request this code, you can ignore this email.\r\n",
		code, purposeText, expiryText,
	)
	htmlBody := fmt.Sprintf(`<!doctype html>
<html lang="en">
<head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"></head>
<body style="box-sizing:border-box;margin:0;padding:36px 16px;background:#F4F6FB;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Arial,sans-serif;color:#272D38;">
  <div style="display:none;max-height:0;overflow:hidden;opacity:0;">Your FIXBACK security code is ready.</div>
  <table role="presentation" width="100%%" cellspacing="0" cellpadding="0" border="0" style="box-sizing:border-box;width:100%%;">
    <tr>
      <td align="center" style="box-sizing:border-box;">
        <table role="presentation" width="100%%" cellspacing="0" cellpadding="0" border="0" style="box-sizing:border-box;max-width:440px;background:#FFFFFF;border:1px solid #E5E9F0;border-radius:24px;box-shadow:0 18px 36px -14px rgba(39,45,56,0.08),0 4px 12px -4px rgba(39,45,56,0.04);">
          <tr>
            <td align="center" style="box-sizing:border-box;padding:32px 32px 12px;">
              <div style="box-sizing:border-box;display:inline-block;padding:12px 14px;background:#5C67A8;border-radius:16px;box-shadow:0 8px 18px -6px rgba(92,103,168,0.35);">
                <div style="box-sizing:border-box;font-size:14px;line-height:1;font-weight:800;letter-spacing:2.2px;color:#FFFFFF;">FIXBACK</div>
              </div>
              <h1 style="box-sizing:border-box;margin:20px 0 8px;font-size:28px;line-height:1.25;font-weight:700;letter-spacing:-0.4px;color:#272D38;">Your verification code</h1>
              <p style="box-sizing:border-box;margin:0;font-size:14px;line-height:1.55;color:#6E7685;">Use this code to %s. It expires in %s.</p>
            </td>
          </tr>
          <tr>
            <td style="box-sizing:border-box;padding:18px 32px 28px;">
              <div style="box-sizing:border-box;padding:18px 14px;text-align:center;background:#EEF0F5;border:1px solid #DCE0E8;border-radius:14px;">
                <div style="box-sizing:border-box;font-size:32px;line-height:1.2;font-weight:800;letter-spacing:9px;color:#46589E;">%s</div>
              </div>
              <p style="box-sizing:border-box;margin:20px 0 0;font-size:13px;line-height:1.6;color:#6E7685;">For your security, do not share this code with anyone. FIXBACK will never ask you to disclose it.</p>
              <p style="box-sizing:border-box;margin:12px 0 0;font-size:12px;line-height:1.55;color:#8D95A5;">If you did not request this code, you can safely ignore this email.</p>
            </td>
          </tr>
          <tr>
            <td align="center" style="box-sizing:border-box;padding:16px 32px;border-top:1px solid #ECEFF4;font-size:12px;line-height:1.5;color:#8D95A5;">This is an automated security email from FIXBACK. Please do not reply.</td>
          </tr>
        </table>
        <div style="box-sizing:border-box;margin-top:18px;font-size:12px;line-height:1.5;color:#8D95A5;">© 2026 FIXBACK</div>
      </td>
    </tr>
  </table>
</body>
</html>`, purposeText, expiryText, code)

	var body strings.Builder
	multipartWriter := multipart.NewWriter(&body)
	plainHeader := make(textproto.MIMEHeader)
	plainHeader.Set("Content-Type", "text/plain; charset=UTF-8")
	plainHeader.Set("Content-Transfer-Encoding", "8bit")
	plainPart, err := multipartWriter.CreatePart(plainHeader)
	if err != nil {
		return &DeliveryError{Operation: "compose plain-text message", Cause: err}
	}
	if _, err := io.WriteString(plainPart, plainBody); err != nil {
		return &DeliveryError{Operation: "write plain-text message", Cause: err}
	}

	htmlHeader := make(textproto.MIMEHeader)
	htmlHeader.Set("Content-Type", "text/html; charset=UTF-8")
	htmlHeader.Set("Content-Transfer-Encoding", "8bit")
	htmlPart, err := multipartWriter.CreatePart(htmlHeader)
	if err != nil {
		return &DeliveryError{Operation: "compose HTML message", Cause: err}
	}
	if _, err := io.WriteString(htmlPart, htmlBody); err != nil {
		return &DeliveryError{Operation: "write HTML message", Cause: err}
	}
	if err := multipartWriter.Close(); err != nil {
		return &DeliveryError{Operation: "finalize email message", Cause: err}
	}

	message := "From: " + s.fromAddress + "\r\n" +
		"To: " + to.Address + "\r\n" +
		"Subject: " + subject + "\r\n" +
		"MIME-Version: 1.0\r\n" +
		"Content-Type: multipart/alternative; boundary=\"" + multipartWriter.Boundary() + "\"\r\n\r\n" +
		body.String()

	if err := client.Mail(s.fromAddress); err != nil {
		return smtpCommandError("MAIL", err)
	}
	if err := client.Rcpt(to.Address); err != nil {
		return smtpCommandError("RCPT", err)
	}
	writer, err := client.Data()
	if err != nil {
		return smtpCommandError("DATA", err)
	}
	if _, err := io.WriteString(writer, message); err != nil {
		_ = writer.Close()
		return &DeliveryError{Operation: "write message", Cause: err}
	}
	if err := writer.Close(); err != nil {
		return smtpCommandError("accept message", err)
	}
	return nil
}

func smtpCommandError(operation string, err error) error {
	var reply *textproto.Error
	if errors.As(err, &reply) {
		return &DeliveryError{StatusCode: reply.Code, Operation: operation, Cause: err}
	}
	return &DeliveryError{Operation: operation, Cause: err}
}
