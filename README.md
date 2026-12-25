# Event Tickets API

Spring Boot 4.1 · Java 25 · PostgreSQL · Flyway · Spring Security (JWT)

> All commands below are run from the root of this repo.

📚 Full documentation is in [`event-tickets-docs`](https://github.com/events-ticket-booking/event-tickets-docs/blob/main/README.md): [requirements](https://github.com/events-ticket-booking/event-tickets-docs/blob/main/requirements.md) · [architecture](https://github.com/events-ticket-booking/event-tickets-docs/blob/main/architecture.md) · [business rules](https://github.com/events-ticket-booking/event-tickets-docs/blob/main/business-rules.md) · [API](https://github.com/events-ticket-booking/event-tickets-docs/blob/main/api.md) · [database](https://github.com/events-ticket-booking/event-tickets-docs/blob/main/database.md) · [security](https://github.com/events-ticket-booking/event-tickets-docs/blob/main/security.md) · [development](https://github.com/events-ticket-booking/event-tickets-docs/blob/main/development.md) · [testing with PowerShell](https://github.com/events-ticket-booking/event-tickets-docs/blob/main/testing-with-powershell.md) · [testing with curl](https://github.com/events-ticket-booking/event-tickets-docs/blob/main/testing-with-curl.md) · [testing with Postman](https://github.com/events-ticket-booking/event-tickets-docs/blob/main/testing-with-postman.md)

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

The API uses the self-hosted PostgreSQL (`192.168.56.2:54311/event_ticket_booking`). Its settings and secrets are read from
`/home/saonang/env/.env` on the server, so that file must exist and contain every variable in `.env.example`.

```sh
# first time only: create the env file, then fill in the values
mkdir -p /home/saonang/env && cp -n .env.example /home/saonang/env/.env && chmod 600 /home/saonang/env/.env

docker compose up -d --build     # builds the jar with JDK 25 in Docker, starts the API on :8090
docker compose logs -f app       # follow API logs
```

Run the tests in a JDK 25 container. They need a separate `event_tickets_test` database; never use `event_ticket_booking`, because the tests delete data:

```sh
docker run --rm -v "$PWD":/workspace -v m2:/root/.m2 -w /workspace \
  -e TEST_DB_URL=jdbc:postgresql://<host>:<port>/event_tickets_test -e DB_USERNAME=<user> -e DB_PASSWORD=<password> \
  eclipse-temurin:25-jdk sh ./mvnw -B verify
```

## Running locally

1. Use the self-hosted database (skip step 2), or your own PostgreSQL:
   - `CREATE DATABASE event_tickets;` and `CREATE DATABASE event_tickets_test;`
2. For your own PostgreSQL, point the app at it:
   ```powershell
   $env:DB_URL="jdbc:postgresql://localhost:5432/event_tickets"
   $env:DB_USERNAME="postgres"; $env:DB_PASSWORD="your-password"
   ```
3. Run:
   ```powershell
   ./mvnw spring-boot:run
   ```

On startup, Flyway creates the tables and an admin account is created: `admin@tickets.local` / `Admin@12345`. Override it with `ADMIN_EMAIL` / `ADMIN_PASSWORD`.

| Env var | Default |
|---|---|
| `DB_URL` | `jdbc:postgresql://192.168.56.2:54311/event_ticket_booking` |
| `DB_USERNAME` / `DB_PASSWORD` | `events_ticket_user` / none, must be set |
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
