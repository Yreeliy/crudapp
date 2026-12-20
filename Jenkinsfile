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
    stage('Promote and verify') {
      steps {
        sh '''
          set -eu
          image="$REGISTRY/crud-web:$BUILD_NUMBER"
          current=$(docker service inspect --format '{{.Spec.TaskTemplate.ContainerSpec.Image}}' labapp_web-server)
          candidate_digest=$(docker image inspect --format '{{range .RepoDigests}}{{println .}}{{end}}' "$image" |
            awk -v repo="$REGISTRY/crud-web" 'index($0, repo "@") == 1 { split($0, a, "@"); print a[2]; exit }')
          promoted=false
          if [ -z "$candidate_digest" ] || [ "${current##*@}" != "$candidate_digest" ]; then
            docker service update --update-order start-first --image "$image" labapp_web-server
            promoted=true
          fi
          for attempt in $(seq 1 18); do
            if curl -fsS --max-time 6 http://192.168.53.11:8190/ > stable.html &&
               grep -qi '<title>' stable.html &&
               ! grep -qiE 'Fatal error|Warning:.*mysqli|Connection refused|Access denied for user' stable.html; then
              docker stack services labapp
              exit 0
            fi
            sleep 5
          done
          if [ "$promoted" = true ]; then
            docker service rollback labapp_web-server
          fi
          exit 1
        '''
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
}
