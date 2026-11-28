# Build multi-etapes : compilation Maven puis image d'execution JRE
FROM maven:3.9-eclipse-temurin-21 AS build
WORKDIR /build
COPY pom.xml ./pom.xml
COPY car-service/pom.xml ./car-service/pom.xml
RUN mvn -q -pl car-service -am dependency:go-offline
COPY car-service/src ./car-service/src
RUN mvn -q -pl car-service -am -DskipTests clean package

FROM eclipse-temurin:21-jre
WORKDIR /app
COPY --from=build /build/car-service/target/car-service-1.0.0.jar app.jar
EXPOSE 8082
ENTRYPOINT ["java", "-jar", "/app/app.jar"]