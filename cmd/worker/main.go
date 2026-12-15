package main

import (
 "context"
 "errors"
 "fmt"
 "log"
 "os"
 "os/signal"
 "syscall"
 "time"

 "FB/internal/bootstrap"
 "FB/internal/platform/config"
 "FB/internal/platform/database"
 platformlogger "FB/internal/platform/logger"
)

func main() {
 if err := run(); err != nil && !errors.Is(err, context.Canceled) { log.Fatal(err) }
}

func run() error {
 cfg, err := config.Load()
 if err != nil { return fmt.Errorf("load config: %w", err) }
 if err := cfg.Auth.ValidateOTPDelivery(); err != nil { return fmt.Errorf("validate OTP delivery secrets: %w", err) }
 recoverySettings, err := config.LoadRecoveryRuntimeConfig(cfg.App.Environment)
 if err != nil { return fmt.Errorf("load recovery runtime configuration: %w", err) }

 dbCtx, cancelDB := context.WithTimeout(context.Background(), 10*time.Second)
 defer cancelDB()
 pool, err := database.Open(dbCtx, cfg.Database)
 if err != nil { return fmt.Errorf("open database: %w", err) }
 defer pool.Close()

 logger := platformlogger.New(cfg.App.Environment)
 worker, err := bootstrap.NewOTPDeliveryWorker(pool, cfg.Auth, recoverySettings, logger)
 if err != nil { return fmt.Errorf("initialize OTP delivery worker: %w", err) }

 ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
 defer stop()
 logger.Info("auth.otp.worker_started")
 err = worker.Run(ctx)
 if errors.Is(err, context.Canceled) { logger.Info("auth.otp.worker_stopped"); return nil }
 if err != nil { return fmt.Errorf("run OTP delivery worker: %w", err) }
 return nil
}
