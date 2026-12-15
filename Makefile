lint:
	golangci-lint run ./...

lint\:changed:
	@echo "Linting only changed packages..."
	@CHANGED_PKGS=$$(git diff --name-only --diff-filter=ACM HEAD | grep '\.go$$' | xargs -I {} dirname {} | sort -u | sed 's|^|./|' | paste -sd ' ' -); \
	if [ -n "$$CHANGED_PKGS" ]; then \
		echo "Changed packages: $$CHANGED_PKGS"; \
		golangci-lint run $$CHANGED_PKGS; \
	else \
		echo "No Go files changed"; \
	fi

build:
	go mod download
	CGO_ENABLED=0 go build -o ./bin/sso-notifier ./cmd/bot/main.go

testserver:
	go mod download
	CGO_ENABLED=0 go build -o ./bin/testserver ./cmd/testserver/main.go

test:
	go test ./...

coverage:
	@echo "Running tests with coverage..."
	@go test -coverprofile=coverage.out ./...
	@echo "Filtering excluded packages..."
	@grep -v -E '(github\.com/Roma7-7-7/sso-notifier/cmd/|github\.com/Roma7-7-7/sso-notifier/internal/dal/migrations/|github\.com/Roma7-7-7/sso-notifier/internal/dal/testutil/|/mocks/)' coverage.out > coverage.filtered.out || true
	@go tool cover -func=coverage.filtered.out | grep total | awk '{print "Total Coverage: " $$3}'

# ==========================================
# Docker
# ==========================================

docker-build: ## Build Docker image
	docker-compose build

docker-up: ## Build and run with Docker Compose
	docker-compose up --build -d

docker-down: ## Stop Docker Compose services
	docker-compose down

# ==========================================
# Schedule API (SwiftBar menu bar status)
# ==========================================

SCHEDULE_API_PID = bin/scheduleapi.pid
SCHEDULE_API_LOG = bin/scheduleapi.log

schedule-api-build:
	CGO_ENABLED=0 go build -o ./bin/scheduleapi ./cmd/scheduleapi

SCHEDULE_API_KEYCHAIN_SERVICE = sso-notifier
SCHEDULE_API_KEYCHAIN_ACCOUNT = proxy-token

# configure via env, e.g. SCHEDULE_API_ADDR=127.0.0.1:5555 make schedule-api-start
# PROXY_TOKEN falls back to the macOS Keychain, but only when SCHEDULE_URL points to a proxy:
# otherwise the token would be sent to oblenergo.cv.ua itself
schedule-api-start: schedule-api-build
	@if [ -f $(SCHEDULE_API_PID) ] && kill -0 $$(cat $(SCHEDULE_API_PID)) 2>/dev/null; then \
		echo "already running (pid $$(cat $(SCHEDULE_API_PID))), use schedule-api-restart to apply changes"; \
	else \
		token="$${PROXY_TOKEN:-}"; \
		if [ -n "$$token" ]; then \
			echo "proxy token: from PROXY_TOKEN env"; \
		elif [ -n "$${SCHEDULE_URL:-}" ] && command -v security >/dev/null 2>&1; then \
			token="$$(security find-generic-password -s $(SCHEDULE_API_KEYCHAIN_SERVICE) -a $(SCHEDULE_API_KEYCHAIN_ACCOUNT) -w 2>/dev/null)"; \
			if [ -n "$$token" ]; then echo "proxy token: from Keychain"; \
			else echo "proxy token: not found in Keychain (service $(SCHEDULE_API_KEYCHAIN_SERVICE), account $(SCHEDULE_API_KEYCHAIN_ACCOUNT)), starting without it"; fi; \
		fi; \
		PROXY_TOKEN="$$token" nohup ./bin/scheduleapi >> $(SCHEDULE_API_LOG) 2>&1 & echo $$! > $(SCHEDULE_API_PID); \
		echo "started (pid $$(cat $(SCHEDULE_API_PID))), logs: $(SCHEDULE_API_LOG)"; \
	fi

schedule-api-stop:
	@if [ -f $(SCHEDULE_API_PID) ] && kill -0 $$(cat $(SCHEDULE_API_PID)) 2>/dev/null; then \
		kill $$(cat $(SCHEDULE_API_PID)) && echo "stopped"; \
	else \
		echo "not running"; \
	fi
	@rm -f $(SCHEDULE_API_PID)

schedule-api-restart: schedule-api-stop schedule-api-start

schedule-api-status:
	@if [ -f $(SCHEDULE_API_PID) ] && kill -0 $$(cat $(SCHEDULE_API_PID)) 2>/dev/null; then \
		echo "running (pid $$(cat $(SCHEDULE_API_PID)))"; \
	else \
		echo "not running"; \
	fi

schedule-api-logs:
	tail -f $(SCHEDULE_API_LOG)
