package smtp

import (
	"context"
	"crypto/tls"
	"errors"
	"fmt"
	"io"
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
	Host string
	Port int
	Username string
	Password string
	From string
	TLSMode string
	Timeout time.Duration
	Expiry time.Duration
}

type Sender struct {
	config Config
	fromAddress string
}

type DeliveryError struct {
	StatusCode int
	Operation string
	Cause error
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

	body := fmt.Sprintf(
		"Your FIXBACK verification code is: %s\r\n\r\n"+
			"Use this code to %s. It expires in %s.\r\n"+
			"Do not share this code with anyone.\r\n\r\n"+
			"If you did not request this code, you can ignore this email.\r\n",
		code, purposeText, s.config.Expiry.Round(time.Second),
	)
	message := "From: " + s.fromAddress + "\r\n" +
		"To: " + to.Address + "\r\n" +
		"Subject: " + subject + "\r\n" +
		"MIME-Version: 1.0\r\n" +
		"Content-Type: text/plain; charset=UTF-8\r\n" +
		"Content-Transfer-Encoding: 8bit\r\n\r\n" + body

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
