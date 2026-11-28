# Build multi-etapes : compilation Maven puis image d'execution JRE
FROM maven:3.9-eclipse-temurin-21 AS build
WORKDIR /build
COPY pom.xml ./pom.xml
COPY client-service/pom.xml ./client-service/pom.xml
RUN mvn -q -pl client-service -am dependency:go-offline
COPY client-service/src ./client-service/src
RUN mvn -q -pl client-service -am -DskipTests clean package

FROM eclipse-temurin:21-jre
WORKDIR /app
COPY --from=build /build/client-service/target/client-service-1.0.0.jar app.jar
EXPOSE 8081
ENTRYPOINT ["java", "-jar", "/app/app.jar"]