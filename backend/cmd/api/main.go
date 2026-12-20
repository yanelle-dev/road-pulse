package main

import (
	"context"
	"encoding/json"
	"fmt"
	"log"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"road_pulse/backend/internal/config"
	"road_pulse/backend/internal/database"
	"road_pulse/backend/internal/handler"
	"road_pulse/backend/internal/osrm"
	"road_pulse/backend/internal/service"
	"road_pulse/backend/internal/sms"

	"github.com/go-chi/chi/v5"
	"github.com/go-chi/chi/v5/middleware"
)

const (
	codeRequestsPerWindow   = 5
	codeVerifiesPerWindow   = 20
	otpLimitWindow          = 10 * time.Minute
	telemetryPerMinute      = 120
	distancePerMinute       = 90
	commentsPerMinute       = 10
	tripsPerMinute          = 30
	perMinuteWindow         = time.Minute
)

func main() {
	cfg := config.Load()
	trustProxy := cfg.TrustProxy

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	log.Println("Подключение к PostGIS...")
	pool, err := database.Connect(ctx, cfg.DatabaseURL)
	if err != nil {
		log.Fatalf("Критическая ошибка: невозможно подключиться к БД: %v", err)
	}
	defer pool.Close()

	if err := database.InitSchema(ctx, pool); err != nil {
		log.Fatalf("Ошибка применения схемы БД: %v", err)
	}
	log.Println("Схема PostGIS, таблицы телеметрии и авторизации успешно готовы")
	if err := database.BackfillActivity(ctx, pool, cfg.ActivityTZ); err != nil {
		log.Printf("Предупреждение: %v", err)
	}


	osrmClient := osrm.NewClient(cfg.OSRMBase)
	telemetryService := service.NewTelemetryService(pool, osrmClient, cfg.ActivityTZ)
	smsProvider := sms.NewProvider(cfg)
	authService := service.NewAuthService(pool, cfg.JWTSecret, smsProvider, cfg.ExposeOTP, cfg.ActivityTZ)
	tripService := service.NewTripService(pool)


	telemetryHandler := handler.NewTelemetryHandler(telemetryService)
	authHandler := handler.NewAuthHandler(authService)
	tripHandler := handler.NewTripHandler(tripService)

	codeLimit := handler.RateLimit(handler.NewRateLimiter(codeRequestsPerWindow, otpLimitWindow), trustProxy)
	verifyLimit := handler.RateLimit(handler.NewRateLimiter(codeVerifiesPerWindow, otpLimitWindow), trustProxy)
	tripLimit := handler.RateLimit(handler.NewRateLimiter(tripsPerMinute, perMinuteWindow), trustProxy)
	telemetryLimit := handler.RateLimit(handler.NewRateLimiter(telemetryPerMinute, perMinuteWindow), trustProxy)
	distanceLimit := handler.RateLimit(handler.NewRateLimiter(distancePerMinute, perMinuteWindow), trustProxy)
	commentLimit := handler.RateLimit(handler.NewRateLimiter(commentsPerMinute, perMinuteWindow), trustProxy)

	r := chi.NewRouter()

	r.Use(middleware.Logger)
	r.Use(middleware.Recoverer)


	r.Get("/health", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		var version string
		if err := pool.QueryRow(r.Context(), "SELECT PostGIS_Version()").Scan(&version); err != nil {
			w.WriteHeader(http.StatusServiceUnavailable)
			_ = json.NewEncoder(w).Encode(map[string]string{"detail": fmt.Sprintf("DB unavailable: %v", err)})
			return
		}
		w.WriteHeader(http.StatusOK)
		_ = json.NewEncoder(w).Encode(map[string]string{"status": "ok", "postgis": version})
	})

	r.Route("/api/v1", func(r chi.Router) {

		r.Route("/auth", func(r chi.Router) {
			r.With(codeLimit).Post("/request-code", authHandler.RequestCode)
			r.With(verifyLimit).Post("/verify-code", authHandler.VerifyCode)
			r.Post("/refresh", authHandler.Refresh)
			r.Post("/logout", authHandler.Logout)


			r.Group(func(r chi.Router) {
				r.Use(handler.RequireAuth(authService))
				r.Get("/me", authHandler.GetMe)
				r.Patch("/me", authHandler.UpdateMe)
				r.Delete("/me", authHandler.DeleteMe)
				r.Post("/sync-stats", authHandler.SyncStats)
				r.With(codeLimit).Post("/change-phone/request-code", authHandler.RequestPhoneChangeCode)
				r.With(verifyLimit).Post("/change-phone/verify", authHandler.ConfirmPhoneChange)
			})
		})


		r.Route("/trips", func(r chi.Router) {
			r.Use(handler.RequireAuth(authService), tripLimit)
			r.Post("/start", tripHandler.StartTrip)
			r.Post("/finish", tripHandler.FinishTrip)
			r.Get("/last", tripHandler.GetLastTrip)
		})


		r.Group(func(r chi.Router) {
			r.Use(handler.RequireAuth(authService))
			r.With(commentLimit).Post("/telemetry/comments", telemetryHandler.PostComment)
		})

		r.Group(func(r chi.Router) {
			r.Use(handler.OptionalAuth(authService))
			r.With(telemetryLimit).Post("/telemetry", telemetryHandler.PostTelemetry)
			r.With(distanceLimit).Post("/telemetry/distance", telemetryHandler.PostDistance)
		})

		r.Get("/telemetry", telemetryHandler.GetTelemetry)
		r.Get("/telemetry/comments", telemetryHandler.GetComments)
	})

	server := &http.Server{
		Addr:         fmt.Sprintf(":%s", cfg.Port),
		Handler:      r,
		ReadTimeout:  10 * time.Second,
		WriteTimeout: 10 * time.Second,
	}

	go func() {
		log.Printf("Дорожный пульс (Road Pulse) Go backend слушает порт :%s", cfg.Port)
		if err := server.ListenAndServe(); err != nil && err != http.ErrServerClosed {
			log.Fatalf("Ошибка HTTP-сервера: %v", err)
		}
	}()

	<-ctx.Done()
	log.Println("Остановка сервиса...")
	shutdownCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	_ = server.Shutdown(shutdownCtx)
}