# Build stage: compiles the jar with JDK 25, so no local Java install is needed.
FROM eclipse-temurin:25-jdk AS build
WORKDIR /workspace

# Download dependencies first so they are cached until pom.xml changes.
COPY mvnw pom.xml ./
COPY .mvn .mvn
RUN --mount=type=cache,target=/root/.m2 sh ./mvnw -B -q dependency:go-offline

COPY src src
RUN --mount=type=cache,target=/root/.m2 sh ./mvnw -B -q package -DskipTests \
	&& cp target/event-tickets-*.jar app.jar

# Runtime stage: JRE only.
FROM eclipse-temurin:25-jre
WORKDIR /app
# curl is for checking the API from inside the container. Must run before USER app (needs root).
RUN apt-get update && apt-get install -y curl && rm -rf /var/lib/apt/lists/*
RUN useradd --system --uid 1001 app
USER app
COPY --from=build /workspace/app.jar app.jar

# Self-hosted PostgreSQL; override with -e DB_URL=... to use another database.
# Secrets (DB_PASSWORD, JWT_SECRET, ADMIN_PASSWORD) are passed at run time, never stored in the image config.
ENV DB_URL=jdbc:postgresql://192.168.56.2:54311/event_ticket_booking \
	DB_USERNAME=events_ticket_user

EXPOSE 8090
ENTRYPOINT ["java", "-jar", "app.jar"]
