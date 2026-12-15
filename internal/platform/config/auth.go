package config

import (
 "crypto/subtle"
 "encoding/base64"
 "errors"
 "fmt"
 "os"
 "strings"
)

type AuthConfig struct {
 JWTSigningKey []byte
 RefreshTokenPepper []byte
 OTPHMACKey []byte
 OTPDeliveryEncryptionKey []byte
 OTPDeliveryEncryptionKeyID string
 AccountRecoveryGrantHMACKey []byte
 RegistrationGrantHMACKey []byte
}

func loadAuthConfig() (AuthConfig, error) {
 jwtKey, err := readBase64Secret("AUTH_JWT_SIGNING_KEY")
 if err != nil { return AuthConfig{}, err }
 refreshPepper, err := readBase64Secret("AUTH_REFRESH_TOKEN_PEPPER")
 if err != nil { return AuthConfig{}, err }
 otpHMACKey, err := readBase64Secret("AUTH_OTP_HMAC_KEY")
 if err != nil { return AuthConfig{}, err }
 otpDeliveryKey, err := readBase64Secret("AUTH_OTP_DELIVERY_ENCRYPTION_KEY")
 if err != nil { return AuthConfig{}, err }
 recoveryGrantKey, err := readBase64Secret("AUTH_ACCOUNT_RECOVERY_GRANT_HMAC_KEY")
 if err != nil { return AuthConfig{}, err }
 registrationGrantKey, err := readBase64Secret("AUTH_REGISTRATION_GRANT_HMAC_KEY")
 if err != nil { return AuthConfig{}, err }

 return AuthConfig{
  JWTSigningKey: jwtKey,
  RefreshTokenPepper: refreshPepper,
  OTPHMACKey: otpHMACKey,
  OTPDeliveryEncryptionKey: otpDeliveryKey,
  OTPDeliveryEncryptionKeyID: strings.TrimSpace(os.Getenv("AUTH_OTP_DELIVERY_ENCRYPTION_KEY_ID")),
  AccountRecoveryGrantHMACKey: recoveryGrantKey,
  RegistrationGrantHMACKey: registrationGrantKey,
 }, nil
}

func (c AuthConfig) Validate() error {
 if len(c.JWTSigningKey) < 32 { return errors.New("AUTH_JWT_SIGNING_KEY must decode to at least 32 bytes") }
 if len(c.RefreshTokenPepper) < 32 { return errors.New("AUTH_REFRESH_TOKEN_PEPPER must decode to at least 32 bytes") }
 if subtle.ConstantTimeCompare(c.JWTSigningKey, c.RefreshTokenPepper) == 1 {
  return errors.New("JWT signing key and refresh token pepper must be different")
 }
 return nil
}

func (c AuthConfig) ValidateOTPDelivery() error {
 if len(c.OTPHMACKey) < 32 { return errors.New("AUTH_OTP_HMAC_KEY must decode to at least 32 bytes") }
 if len(c.OTPDeliveryEncryptionKey) != 32 { return errors.New("AUTH_OTP_DELIVERY_ENCRYPTION_KEY must decode to exactly 32 bytes") }
 if strings.TrimSpace(c.OTPDeliveryEncryptionKeyID) == "" { return errors.New("AUTH_OTP_DELIVERY_ENCRYPTION_KEY_ID is required") }
 if len(c.OTPHMACKey) == len(c.OTPDeliveryEncryptionKey) &&
  subtle.ConstantTimeCompare(c.OTPHMACKey, c.OTPDeliveryEncryptionKey) == 1 {
  return errors.New("OTP HMAC and delivery encryption keys must be independent")
 }
 return nil
}

func (c AuthConfig) ValidateRecovery() error {
 if err := c.Validate(); err != nil { return err }
 if err := c.ValidateOTPDelivery(); err != nil { return err }
 if len(c.AccountRecoveryGrantHMACKey) < 32 {
  return errors.New("AUTH_ACCOUNT_RECOVERY_GRANT_HMAC_KEY must decode to at least 32 bytes")
 }
 if len(c.RegistrationGrantHMACKey) < 32 {
  return errors.New("AUTH_REGISTRATION_GRANT_HMAC_KEY must decode to at least 32 bytes")
 }
 keys := [][]byte{c.JWTSigningKey, c.RefreshTokenPepper, c.OTPHMACKey, c.OTPDeliveryEncryptionKey, c.AccountRecoveryGrantHMACKey, c.RegistrationGrantHMACKey}
 for i := range keys {
  for j := i + 1; j < len(keys); j++ {
   if len(keys[i]) == len(keys[j]) && subtle.ConstantTimeCompare(keys[i], keys[j]) == 1 {
    return errors.New("authentication, OTP, encryption, account recovery, and registration secrets must be independent")
   }
  }
 }
 return nil
}

func readBase64Secret(name string) ([]byte, error) {
 raw := strings.TrimSpace(os.Getenv(name))
 if raw == "" { return nil, nil }
 decoded, err := base64.StdEncoding.DecodeString(raw)
 if err != nil { return nil, fmt.Errorf("%s must be standard base64: %w", name, err) }
 if len(decoded) < 32 { return nil, fmt.Errorf("%s must decode to at least 32 bytes", name) }
 return decoded, nil
}
