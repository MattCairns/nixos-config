# Plane (https://plane.so) project tracker, self-hosted at http://192.168.1.189
# for the home LAN (a UniFi DHCP reservation pins that address) and at
# http://127.0.0.1 locally.
#
# The plane-aio-community image runs every Plane process in one container; it
# still needs Postgres, Redis (Valkey), RabbitMQ and S3 storage beside it.
# Image versions follow Plane's own community docker-compose.yml.
#
# The AIO image forces USE_MINIO=0, so file URLs point straight at
# AWS_S3_ENDPOINT_URL, which browsers and the Plane container must both reach,
# so storage is published on the LAN IP too. Docker's published ports bypass the
# NixOS firewall, so they are bound to the LAN IP rather than every interface;
# ip_nonlocal_bind lets the containers start while away from home.
#
# Secrets are generated once into /var/lib/plane/env (persisted). Data lives in
# named docker volumes under the already persisted /var/lib/docker.
{pkgs, ...}: let
  lanIP = "192.168.1.189";
  network = "plane";
  envFile = "/var/lib/plane/env";
  s3Port = "19000";
  containers = ["plane-db" "plane-redis" "plane-mq" "plane-minio" "plane"];
  common = {
    networks = [network];
    environmentFiles = [envFile];
  };
in {
  boot.kernel.sysctl."net.ipv4.ip_nonlocal_bind" = 1;

  environment.persistence."/persist".directories = [
    {
      directory = "/var/lib/plane";
      mode = "0700";
    }
  ];

  systemd.services = let
    deps = {
      requires = ["plane-setup.service"];
      after = ["plane-setup.service"];
    };
  in
    {
      plane-setup = {
        description = "Create the Plane docker network and secrets";
        after = ["docker.service"];
        requires = ["docker.service"];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
        };
        path = [pkgs.docker pkgs.openssl];
        script = ''
          docker network inspect ${network} >/dev/null 2>&1 || docker network create ${network}
          if [ ! -s ${envFile} ]; then
            umask 077
            mkdir -p "$(dirname ${envFile})"
            db=$(openssl rand -hex 24)
            mq=$(openssl rand -hex 24)
            s3=$(openssl rand -hex 24)
            cat > ${envFile} <<EOF
          POSTGRES_USER=plane
          POSTGRES_DB=plane
          POSTGRES_PASSWORD=$db
          RABBITMQ_DEFAULT_USER=plane
          RABBITMQ_DEFAULT_PASS=$mq
          RABBITMQ_DEFAULT_VHOST=plane
          MINIO_ROOT_USER=plane
          MINIO_ROOT_PASSWORD=$s3
          DATABASE_URL=postgresql://plane:$db@plane-db:5432/plane
          REDIS_URL=redis://plane-redis:6379/
          AMQP_URL=amqp://plane:$mq@plane-mq:5672/plane
          AWS_ACCESS_KEY_ID=plane
          AWS_SECRET_ACCESS_KEY=$s3
          SECRET_KEY=$(openssl rand -hex 32)
          LIVE_SERVER_SECRET_KEY=$(openssl rand -hex 32)
          EOF
          fi
        '';
      };
    }
    // builtins.listToAttrs (map (name: {
        name = "docker-${name}";
        value = deps;
      })
      containers);

  virtualisation.oci-containers = {
    backend = "docker";
    containers = {
      plane-db =
        common
        // {
          image = "postgres:15.7-alpine";
          log-driver = "json-file";
          cmd = ["postgres" "-c" "max_connections=1000"];
          volumes = ["plane-pgdata:/var/lib/postgresql/data"];
        };

      plane-redis =
        common
        // {
          image = "valkey/valkey:7.2.11-alpine";
          volumes = ["plane-redis:/data"];
        };

      plane-mq =
        common
        // {
          image = "rabbitmq:3.13.6-management-alpine";
          volumes = ["plane-mq:/var/lib/rabbitmq"];
        };

      plane-minio =
        common
        // {
          image = "docker.io/pgsty/silo:RELEASE.2026-09-16T00-00-00Z";
          cmd = ["server" "/export" "--address" ":${s3Port}" "--console-address" ":9090"];
          volumes = ["plane-uploads:/export"];
          ports = ["127.0.0.1:${s3Port}:${s3Port}" "${lanIP}:${s3Port}:${s3Port}"];
        };

      plane =
        common
        // {
          image = "makeplane/plane-aio-community:v1.5.1";
          dependsOn = ["plane-db" "plane-redis" "plane-mq" "plane-minio"];
          environment = {
            DOMAIN_NAME = lanIP;
            AWS_REGION = "us-east-1";
            AWS_S3_BUCKET_NAME = "uploads";
            AWS_S3_ENDPOINT_URL = "http://${lanIP}:${s3Port}";
          };
          volumes = ["plane-logs:/app/logs"];
          ports = ["127.0.0.1:80:80" "${lanIP}:80:80"];
          extraOptions = ["--stop-timeout=30"];
        };
    };
  };
}
