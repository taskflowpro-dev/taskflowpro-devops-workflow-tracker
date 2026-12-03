pipeline {
    agent {
        label 'rootless-docker'
    }

    options {
        timestamps()
        skipDefaultCheckout()
        disableConcurrentBuilds()
        timeout(time: 30, unit: 'MINUTES')
    }

    environment {
        DOCKERHUB_USER = 'hirukshanan'
        DOCKER_HOST = 'unix:///run/user/1001/docker.sock'
        DOCKER_BUILDKIT = '1'
        NEXT_PUBLIC_API_URL = 'http://localhost:8081'
    }

    stages {
        stage('Checkout') {
            steps {
                script {
                    def scmVars = checkout scm
                    env.SHORT_SHA = sh(
                        script: 'git rev-parse --short=7 HEAD',
                        returnStdout: true
                    ).trim()

                    env.API_REPO = "${env.DOCKERHUB_USER}/taskflow-backend"
                    env.WEB_REPO = "${env.DOCKERHUB_USER}/taskflow-frontend"

                    withEnv(["CHECKED_OUT_BRANCH=${scmVars?.GIT_BRANCH ?: ''}"]) {
                        env.PUBLISH_LATEST = sh(
                            returnStdout: true,
                            script: '''
                                set -eu
                                if [ -z "${CHANGE_ID:-}${CHANGE_BRANCH:-}${CHANGE_TARGET:-}${TAG_NAME:-}" ] &&
                                   { [ -z "${BRANCH_NAME:-}" ] || [ "$BRANCH_NAME" = main ]; } &&
                                   [ "$CHECKED_OUT_BRANCH" = origin/main ] &&
                                   main_sha=$(git rev-parse --verify refs/remotes/origin/main 2>/dev/null) &&
                                   [ "$(git rev-parse HEAD)" = "$main_sha" ]; then
                                    printf 'true'
                                else
                                    printf 'false'
                                fi
                            '''
                        ).trim()
                    }
                }

                echo "Building commit: ${env.SHORT_SHA}"
            }
        }

        stage('Verify Docker') {
            steps {
                sh '''
                    set -eu
                    echo "Running as:"
                    whoami

                    echo "Docker socket:"
                    echo "$DOCKER_HOST"

                    docker context show
                    docker info
                '''
            }
        }

        stage('Validate Terraform') {
            steps {
                dir('terraform') {
                    sh '''
                        set -eu
                        if ! command -v terraform >/dev/null 2>&1; then
                            echo 'Install Terraform on the rootless-docker agent and make it available on its PATH.' >&2
                            exit 1
                        fi

                        export TF_VAR_docker_host="$DOCKER_HOST"
                        terraform version
                        terraform fmt -check -recursive
                        terraform init -backend=false -input=false -lockfile=readonly
                        terraform validate
                    '''
                }
            }
        }

        stage('Build Backend Image') {
            steps {
                sh '''
                    set -eu

                    docker build \
                        -f backend/Dockerfile.backend \
                        -t "$API_REPO:$SHORT_SHA" \
                        .
                '''
            }
        }

        stage('Build Frontend Image') {
            steps {
                sh '''
                    set -eu

                    docker build \
                        -f frontend/Dockerfile.frontend \
                        --build-arg NEXT_PUBLIC_API_URL="$NEXT_PUBLIC_API_URL" \
                        -t "$WEB_REPO:$SHORT_SHA" \
                        frontend
                '''
            }
        }

        stage('Push Images to Docker Hub') {
            steps {
                withCredentials([
                    usernamePassword(
                        credentialsId: 'taskflow-dockerhub-credentials',
                        usernameVariable: 'DH_USER',
                        passwordVariable: 'DH_TOKEN'
                    )
                ]) {
                    sh '''
                        set -eu
                        set +x

                        export DOCKER_CONFIG="$WORKSPACE@tmp/docker-config"
                        mkdir -p "$DOCKER_CONFIG"

                        trap 'docker logout >/dev/null 2>&1 || true; rm -rf "$DOCKER_CONFIG"' EXIT

                        echo "$DH_TOKEN" | docker login \
                            -u "$DH_USER" \
                            --password-stdin

                        docker push "$API_REPO:$SHORT_SHA"
                        docker push "$WEB_REPO:$SHORT_SHA"

                        if [ "$PUBLISH_LATEST" = true ]; then
                            docker tag "$API_REPO:$SHORT_SHA" "$API_REPO:latest"
                            docker tag "$WEB_REPO:$SHORT_SHA" "$WEB_REPO:latest"
                            docker push "$API_REPO:latest"
                            docker push "$WEB_REPO:latest"
                        fi
                    '''
                }
            }
        }
    }

    post {
        success {
            echo """
            ========================================
                 TASKFLOW PRO CI SUCCESS
            ========================================
            Backend:  ${env.API_REPO}:${env.SHORT_SHA}
            Frontend: ${env.WEB_REPO}:${env.SHORT_SHA}

            ${env.PUBLISH_LATEST == 'true' ? 'Published both commit tags and both latest tags.' : 'Published both commit tags.'}
            ========================================
            """
        }

        failure {
            echo 'TaskFlow Pro CI pipeline failed. Check stage logs.'
        }

        always {
            sh '''
                docker image prune -f >/dev/null 2>&1 || true
            '''
        }
    }
}
