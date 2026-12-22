# Event Tickets API

Spring Boot 4.1 · Java 25 · PostgreSQL · Flyway · Spring Security (JWT)

> All commands below are run from this `backend/` folder.

📚 Full documentation is in [`docs/`](../docs/README.md): [requirements](../docs/requirements.md) · [architecture](../docs/architecture.md) · [business rules](../docs/business-rules.md) · [API](../docs/api.md) · [database](../docs/database.md) · [security](../docs/security.md) · [development](../docs/development.md) · [testing with PowerShell](../docs/testing-with-powershell.md) · [testing with curl](../docs/testing-with-curl.md) · [testing with Postman](../docs/testing-with-postman.md)

## Business rules

| # | Rule | How it's enforced |
|---|------|-------------------|
| 01 | No overbooking: asking for more tickets than seats left → **409** | `Event.reserveSeats()` under a `SELECT … FOR UPDATE` row lock (`EventRepository.findByIdForUpdate`), plus a DB `CHECK (available_seats BETWEEN 0 AND total_seats)` |
| 02 | Seats stay correct: booking takes seats, cancelling gives them back | `BookingService.create` / `cancel`; booking row locked so it can't be cancelled twice (2nd cancel → **409**) |
| 03 | Max 4 tickets per booking: quantity outside 1–4 → **400** | `@Min(1) @Max(4)` on `BookingRequest.quantity`, plus a DB `CHECK` |
| 04 | Price comes from the server | `BookingRequest` has no price field; `Booking` copies `event.price` and computes `price × quantity` |
| 05 | Event is CANCELLED → **409** | `Event.reserveSeats()` |
| 06 | Customers can view/cancel only their own bookings → **403** | `BookingService.checkAccess()` (admins can see all) |

Errors are returned as RFC 9457 `application/problem+json`.

## Project structure

```
src/main/java/com/devtraining/tickets
├── EventTicketsApplication.java
├── config/            SecurityConfig (JWT, roles), JwtProperties, AdminProperties, AdminAccountInitializer
├── common/exception/  ApiException → NotFound(404) / Conflict(409) / Forbidden(403), GlobalExceptionHandler
├── auth/              AuthController, AuthService, JwtService, CurrentUser, dto/
├── user/              User entity, Role, UserRepository, UserResponse
├── event/             Event entity, EventStatus, EventRepository, EventService, EventController, dto/
└── booking/           Booking entity, BookingStatus, BookingRepository, BookingService, BookingController, dto/
src/main/resources
├── application.yml
└── db/migration/V1__init_schema.sql   (Flyway; Hibernate only validates the schema)
```

Each feature package follows **Controller → Service → Repository → Entity**. Controllers use DTO records only and never return entities. Business rules live in the entities and services.

## Running with Docker only (no JDK needed)

```sh
docker compose up -d --build     # builds the jar with JDK 25 in Docker, starts PostgreSQL + API on :8090
docker compose logs -f app       # follow API logs
```

Run the tests in a JDK 25 container (PostgreSQL must be up):

```sh
docker run --rm --network dev_training_backend_default -v "$PWD":/workspace -v m2:/root/.m2 -w /workspace \
  -e TEST_DB_URL=jdbc:postgresql://postgres:5432/event_tickets_test eclipse-temurin:25-jdk sh ./mvnw -B verify
```

## Deploying with the self-hosted database

`docker-compose.deploy.yml` runs only the API, connected to PostgreSQL at `192.168.56.2:54311/kajidb`.
The Docker host must be able to reach that address.

```sh
# first time only: create the env file on the server, then fill in the values
mkdir -p /home/saonang/env && cp -n .env.example /home/saonang/env/.env && chmod 600 /home/saonang/env/.env
docker compose -f docker-compose.deploy.yml up -d --build
docker compose -f docker-compose.deploy.yml logs -f app
```

It uses port 8090 like the dev stack, so stop that first (`docker compose down`).

## Running locally

1. Start PostgreSQL. Either:
   - `docker compose up -d` (also creates the `event_tickets_test` database), or
   - your own PostgreSQL: `CREATE DATABASE event_tickets;` and `CREATE DATABASE event_tickets_test;`
2. Point the app at it (the default is the self-hosted database):
   ```powershell
   $env:DB_URL="jdbc:postgresql://localhost:5434/event_tickets"
   $env:DB_USERNAME="postgres"; $env:DB_PASSWORD="your-password"
   ```
3. Run:
   ```powershell
   ./mvnw spring-boot:run
   ```

On startup, Flyway creates the tables and an admin account is created: `admin@tickets.local` / `Admin@12345`. Override it with `ADMIN_EMAIL` / `ADMIN_PASSWORD`.

| Env var | Default |
|---|---|
| `DB_URL` | `jdbc:postgresql://192.168.56.2:54311/kajidb` |
| `DB_USERNAME` / `DB_PASSWORD` | `kaji` / see `application.yml` |
| `JWT_SECRET` | dev-only value. **Set a random secret of 32+ characters in production** |
| `JWT_EXPIRATION` | `1h` |
| `PORT` | `8090` |

## API

| Method | Path | Access |
|---|---|---|
| POST | `/api/auth/register` | public (always creates a CUSTOMER) |
| POST | `/api/auth/login` | public → returns `accessToken` |
| GET | `/api/auth/me` | authenticated |
| GET | `/api/events`, `/api/events/{id}` | public |
| POST | `/api/events` | ADMIN |
| PUT | `/api/events/{id}` | ADMIN |
| POST | `/api/events/{id}/cancel` | ADMIN |
| POST | `/api/bookings` | authenticated `{ "eventId": 1, "quantity": 2 }` |
| GET | `/api/bookings` | own bookings (admin: all) |
| GET | `/api/bookings/{id}` | owner or admin |
| POST | `/api/bookings/{id}/cancel` | owner or admin |

Send the token as `Authorization: Bearer <accessToken>`. Ready-made requests are in [`api.http`](api.http).

## Tests

```powershell
./mvnw test      # unit tests (BookingServiceTest), no database needed
./mvnw verify    # + BookingApiIT: end-to-end and concurrency tests against event_tickets_test
```
