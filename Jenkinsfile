pipeline {
  agent { label 'swarm-manager' }
  options { disableConcurrentBuilds(); timeout(time: 20, unit: 'MINUTES') }
  parameters {
    booleanParam(name: 'PUBLISH_DOCKER_HUB', defaultValue: false, description: 'Publish the tested images in yreeliy/pushtestrepo')
  }
  environment {
    DOCKER_HOST = 'tcp://192.168.53.11:2376'
    DOCKER_TLS_VERIFY = '1'
    DOCKER_CERT_PATH = '/lab/docker'
    REGISTRY = '192.168.53.11:5500'
  }
  stages {
    stage('Validate PHP and Compose') {
      steps {
        sh '''
          set -eu
          find app -name '*.php' -print0 | xargs -0 -n1 php84 -l
          docker version --format '{{.Server.Version}}'
          docker compose version
        '''
      }
    }
    stage('Check worker agents') {
      parallel {
        stage('Worker 1') {
          agent { label 'swarm-worker1' }
          steps { sh 'hostname; docker compose version; docker version --format "{{.Server.Version}}"' }
        }
        stage('Worker 2') {
          agent { label 'swarm-worker2' }
          steps { sh 'hostname; docker compose version; docker version --format "{{.Server.Version}}"' }
        }
      }
    }
    stage('Build and publish lab images') {
      steps {
        sh '''
          set -eu
          docker build -f php.Dockerfile -t "$REGISTRY/crud-web:$BUILD_NUMBER" .
          docker build -f mysql.Dockerfile -t "$REGISTRY/crud-db:$BUILD_NUMBER" .
          docker push "$REGISTRY/crud-web:$BUILD_NUMBER"
          docker push "$REGISTRY/crud-db:$BUILD_NUMBER"
        '''
      }
    }
    stage('Canary deploy and smoke test') {
      steps {
        withCredentials([string(credentialsId: 'lab-crud-db-password', variable: 'MYSQL_ROOT_PASSWORD')]) {
          sh '''
            set -eu
            docker stack deploy --compose-file docker-compose_canary.yaml labcanary
            for attempt in $(seq 1 36); do
              if curl -fsS --max-time 4 http://192.168.53.11:8191/ > canary.html &&
                 grep -qi '<title>' canary.html &&
                 ! grep -qiE 'Fatal error|Warning:.*mysqli|Connection refused|Access denied for user' canary.html; then
                   grep -io '<title>[^<]*' canary.html | head -n 1
                   exit 0
              fi
              sleep 5
            done
            docker stack ps labcanary --no-trunc
            exit 1
          '''
        }
      }
    }
    stage('Show the build-only site') {
      steps {
        sh 'docker stack services labcanary'
        echo 'Build-only site is ready at http://127.0.0.1:8191/ on the VirtualBox host'
        sleep time: 60, unit: 'SECONDS'
      }
    }
    stage('Publish tested images to Docker Hub') {
      when { expression { params.PUBLISH_DOCKER_HUB } }
      steps {
        withCredentials([usernamePassword(credentialsId: 'docker-hub-credentials',
            usernameVariable: 'HUB_USER', passwordVariable: 'HUB_SECRET')]) {
          sh '''
            set +x
            set -eu
            export DOCKER_CONFIG="$(mktemp -d)"
            trap 'docker logout >/dev/null 2>&1 || true; rm -f "$DOCKER_CONFIG/config.json"; rmdir "$DOCKER_CONFIG"' EXIT
            printf '%s' "$HUB_SECRET" | docker login --username "$HUB_USER" --password-stdin
            for image in web db; do
              remote="yreeliy/pushtestrepo:swarm-${image}-$BUILD_NUMBER"
              docker tag "$REGISTRY/crud-${image}:$BUILD_NUMBER" "$remote"
              docker push "$remote"
            done
          '''
        }
      }
    }
  }
  post {
    cleanup {
      sh '''
        set -eu
        if docker stack ls --format '{{.Name}}' | grep -Fxq labcanary; then
          docker stack rm labcanary
        fi
        for attempt in $(seq 1 30); do
          remaining=$(docker service ls --quiet --filter 'label=com.docker.stack.namespace=labcanary')
          if [ -z "$remaining" ] &&
             ! curl -sS --max-time 2 -o /dev/null http://192.168.53.11:8191/ 2>/dev/null; then
            echo 'Build-only site and database stopped'
            exit 0
          fi
          sleep 2
        done
        echo 'The temporary stack did not stop in time' >&2
        exit 1
      '''
    }
  }
}
