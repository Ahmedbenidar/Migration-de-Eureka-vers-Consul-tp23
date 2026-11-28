# Build multi-etapes : compilation Maven puis image d'execution JRE
FROM maven:3.9-eclipse-temurin-21 AS build
WORKDIR /build
COPY pom.xml ./pom.xml
COPY gateway/pom.xml ./gateway/pom.xml
RUN mvn -q -pl gateway -am dependency:go-offline
COPY gateway/src ./gateway/src
RUN mvn -q -pl gateway -am -DskipTests clean package

FROM eclipse-temurin:21-jre
WORKDIR /app
COPY --from=build /build/gateway/target/gateway-1.0.0.jar app.jar
EXPOSE 8888
ENTRYPOINT ["java", "-jar", "/app/app.jar"]