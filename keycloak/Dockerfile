# Keycloak with pre-configured KIE realm for AWS ECS/Fargate deployment
FROM quay.io/keycloak/keycloak:26.0.5

# Copy realm configuration for import
COPY kie-realm.json /opt/keycloak/data/import/kie-realm.json

# Build optimized Keycloak with PostgreSQL and health endpoints
# These are BUILD-TIME options in Keycloak 26+ and must be set during build
RUN /opt/keycloak/bin/kc.sh build --db=postgres --health-enabled=true

# Set entrypoint to start in production mode
ENTRYPOINT ["/opt/keycloak/bin/kc.sh"]

# Runtime configuration for ALB/HTTPS termination:
# --proxy-headers=xforwarded: Trust X-Forwarded-* headers from ALB
# --hostname=https://keycloak.aletyx.dev: Full URL for frontend
# --hostname-admin=https://keycloak.aletyx.dev: Admin console URL
# --hostname-backchannel-dynamic=true: Allow backend to use internal URLs
# --http-enabled=true: Allow internal HTTP from ALB (HTTPS terminates at ALB)
CMD ["start", "--optimized", "--import-realm", \
     "--spi-import-importer-dir-strategy=OVERWRITE_EXISTING", \
     "--proxy-headers=xforwarded", \
     "--hostname=https://keycloak.aletyx.dev", \
     "--hostname-admin=https://keycloak.aletyx.dev", \
     "--hostname-backchannel-dynamic=true", \
     "--http-enabled=true"]
