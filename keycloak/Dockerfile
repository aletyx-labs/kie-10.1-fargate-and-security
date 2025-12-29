# Keycloak with pre-configured KIE realm for AWS ECS/Fargate deployment
FROM quay.io/keycloak/keycloak:26.0.5

# Copy realm configuration for import
COPY kie-realm.json /opt/keycloak/data/import/kie-realm.json

# Build optimized Keycloak
RUN /opt/keycloak/bin/kc.sh build

# Set entrypoint to start with realm import
ENTRYPOINT ["/opt/keycloak/bin/kc.sh"]
CMD ["start", "--optimized", "--import-realm", "--hostname-strict=false", "--http-enabled=true"]
