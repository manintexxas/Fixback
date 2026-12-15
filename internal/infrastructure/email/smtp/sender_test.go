package smtp

import (
	"bufio"
	"context"
	"errors"
	"fmt"
	"io"
	"net"
	"net/textproto"
	"strings"
	"testing"
	"time"

	domainotp "FB/internal/domain/otp"
)

func TestSenderSendsRecoveryOTPThroughSMTPProtocol(t *testing.T) {
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatalf("listen for SMTP test server: %v", err)
	}
	defer listener.Close()

	messageChannel := make(chan string, 1)
	serverError := make(chan error, 1)

	go func() {
		connection, acceptErr := listener.Accept()
		if acceptErr != nil {
			serverError <- acceptErr
			return
		}
		defer connection.Close()

		reader := bufio.NewReader(connection)
		writer := bufio.NewWriter(connection)
		write := func(value string) error {
			if _, writeErr := io.WriteString(writer, value); writeErr != nil {
				return writeErr
			}
			return writer.Flush()
		}

		if err := write("220 localhost ESMTP ready\r\n"); err != nil {
			serverError <- err
			return
		}

		var message strings.Builder
		for {
			line, readErr := reader.ReadString('\n')
			if readErr != nil {
				serverError <- readErr
				return
			}
			command := strings.TrimRight(line, "\r\n")

			switch {
			case strings.HasPrefix(command, "EHLO ") || strings.HasPrefix(command, "HELO "):
				if err := write("250-localhost\r\n250 OK\r\n"); err != nil {
					serverError <- err
					return
				}
			case strings.HasPrefix(command, "MAIL FROM:"):
				if err := write("250 sender accepted\r\n"); err != nil {
					serverError <- err
					return
				}
			case strings.HasPrefix(command, "RCPT TO:"):
				if err := write("250 recipient accepted\r\n"); err != nil {
					serverError <- err
					return
				}
			case command == "DATA":
				if err := write("354 end with <CRLF>.<CRLF>\r\n"); err != nil {
					serverError <- err
					return
				}
				message.Reset()
				for {
					dataLine, dataErr := reader.ReadString('\n')
					if dataErr != nil {
						serverError <- dataErr
						return
					}
					if dataLine == ".\r\n" {
						break
					}
					message.WriteString(dataLine)
				}
				messageChannel <- message.String()
				if err := write("250 message accepted\r\n"); err != nil {
					serverError <- err
					return
				}
				serverError <- nil
				return
			case command == "QUIT":
				_ = write("221 goodbye\r\n")
				serverError <- nil
				return
			default:
				serverError <- fmt.Errorf("unexpected SMTP command %q", command)
				return
			}
		}
	}()

	host, portText, err := net.SplitHostPort(listener.Addr().String())
	if err != nil {
		t.Fatalf("split SMTP listener address: %v", err)
	}
	var port int
	if _, err := fmt.Sscanf(portText, "%d", &port); err != nil {
		t.Fatalf("parse SMTP listener port: %v", err)
	}
	sender, err := NewSender(Config{
		Host: host,
		Port: port,
		From: "noreply@example.test",
		TLSMode: "none",
		Timeout: 3 * time.Second,
		Expiry: 5 * time.Minute,
	})
	if err != nil {
		t.Fatalf("create SMTP sender: %v", err)
	}
	if err := sender.SendOTP(
		context.Background(),
		"person@example.test",
		domainotp.PurposeAccountRecovery,
		"001234",
	); err != nil {
		t.Fatalf("send recovery OTP through SMTP: %v", err)
	}

	select {
	case message := <-messageChannel:
		if !strings.Contains(message, "Subject: Your FIXBACK account recovery code") {
			t.Fatalf("SMTP message has unexpected subject: %q", message)
		}
		if !strings.Contains(message, "001234") {
			t.Fatalf("SMTP message omitted the six-digit OTP: %q", message)
		}
		if !strings.Contains(message, "Content-Type: multipart/alternative;") ||
			!strings.Contains(message, "Content-Type: text/plain; charset=UTF-8") ||
			!strings.Contains(message, "Content-Type: text/html; charset=UTF-8") {
			t.Fatalf("SMTP message is missing the plain-text and HTML alternatives: %q", message)
		}
		if !strings.Contains(message, "<div style=\"font-size:22px;font-weight:800;letter-spacing:1.8px;color:#2463a6;\">FIXBACK</div>") {
			t.Fatalf("HTML email does not contain the FIXBACK wordmark: %q", message)
		}
		if !strings.Contains(message, "person@example.test") ||
			!strings.Contains(message, "noreply@example.test") {
			t.Fatalf("SMTP message has unexpected envelope addresses: %q", message)
		}
	case <-time.After(4 * time.Second):
		t.Fatal("timed out waiting for SMTP message")
	}

	select {
	case err := <-serverError:
		if err != nil {
			t.Fatalf("SMTP test server: %v", err)
		}
	case <-time.After(4 * time.Second):
		t.Fatal("SMTP client did not close the protocol session")
	}
}

func TestSMTPCommandErrorClassifiesTemporaryAndPermanentReplies(t *testing.T) {
	tests := []struct {
		name          string
		code          int
		wantTemporary bool
	}{
		{name: "temporary 4xx", code: 451, wantTemporary: true},
		{name: "permanent 5xx", code: 550, wantTemporary: false},
	}

	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			err := smtpCommandError("RCPT", &textproto.Error{
				Code: test.code,
				Msg:  "test server response",
			})
			var deliveryErr *DeliveryError
			if !errors.As(err, &deliveryErr) {
				t.Fatalf("error type = %T, want *DeliveryError", err)
			}
			if deliveryErr.StatusCode != test.code {
				t.Fatalf("SMTP status = %d, want %d", deliveryErr.StatusCode, test.code)
			}
			if deliveryErr.Temporary() != test.wantTemporary {
				t.Fatalf("Temporary() = %t, want %t", deliveryErr.Temporary(), test.wantTemporary)
			}
		})
	}
}

func TestSMTPTransportErrorClassificationDoesNotRetryStaticFailures(t *testing.T) {
	static := &DeliveryError{Operation: "STARTTLS", Cause: errors.New("server did not advertise STARTTLS")}
	if static.Temporary() {
		t.Fatal("static SMTP configuration/protocol rejection must not be retried")
	}

	transport := &DeliveryError{Operation: "connect", Cause: &net.OpError{Op: "dial", Net: "tcp", Err: errors.New("connection refused")}}
	if !transport.Temporary() {
		t.Fatal("network transport failure should be retryable")
	}
}
