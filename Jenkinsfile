pipeline {
    agent {
        label 'rootless-docker'
    }

    options {
        timestamps()
        disableConcurrentBuilds()
        skipDefaultCheckout()
        timeout(time: 30, unit: 'MINUTES')
    }

    environment {
        DOCKERHUB_USER = 'hirukshanan'
        DOCKER_HOST = 'unix:///run/user/1001/docker.sock'
        DOCKER_BUILDKIT = '1'

        NEXT_PUBLIC_API_URL = 'http://localhost:8081'
        POSTGRES_IMAGE = 'postgres:16'
    }

    stages {
        stage('Checkout') {
            steps {
                script {
                    def checkoutVars = checkout scm
                    def gitBranch = checkoutVars.GIT_BRANCH ?: ''
                    def branchName = env.BRANCH_NAME ?: (
                        gitBranch.replaceFirst(/^(refs\/heads\/|(?:refs\/remotes\/)?[^\/]+\/)/, '')
                        ?: checkoutVars.GIT_LOCAL_BRANCH
                    )
                    env.IS_MAIN_BRANCH = (branchName == 'main').toString()

                    env.SHORT_SHA = sh(
                        script: 'git rev-parse --short=7 HEAD',
                        returnStdout: true
                    ).trim()

                    env.API_REPO = "${env.DOCKERHUB_USER}/taskflow-backend"
                    env.WEB_REPO = "${env.DOCKERHUB_USER}/taskflow-frontend"
                    env.DB_REPO = "${env.DOCKERHUB_USER}/taskflow-postgres"
                }

                echo "Building commit: ${env.SHORT_SHA}"
            }
        }

        stage('Verify Docker') {
            steps {
                sh '''
                    set -eu
                    whoami
                    echo "$DOCKER_HOST"
                    docker context show
                    docker info
                '''
            }
        }

        stage('Build Backend Image') {
            steps {
                sh '''
                    set -eu

                    docker build \
                        -f backend/Dockerfile.backend \
                        -t "$API_REPO:$SHORT_SHA" \
                        -t "$API_REPO:latest" \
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
                        -t "$WEB_REPO:latest" \
                        frontend
                '''
            }
        }

        stage('Pull PostgreSQL Image') {
            when {
                expression { env.IS_MAIN_BRANCH == 'true' }
            }
            steps {
                sh 'docker pull "$POSTGRES_IMAGE"'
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

                        push_and_record_digest() {
                            image="$1"
                            digest_file="$2"

                            push_output=$(docker push "$image") || return 1
                            printf '%s\\n' "$push_output"

                            digest=$(printf '%s\\n' "$push_output" |
                                awk '$2 == "digest:" && $4 == "size:" { digest = $3 } END { print digest }')

                            if ! printf '%s\\n' "$digest" | grep -Eq '^sha256:[a-f0-9]{64}$'; then
                                echo "Could not read the pushed digest for $image" >&2
                                return 1
                            fi

                            printf '%s\\n' "$digest" > "$digest_file"
                        }

                        push_and_record_digest "$API_REPO:$SHORT_SHA" "$WORKSPACE@tmp/taskflow-api.digest"
                        docker push "$API_REPO:latest"

                        push_and_record_digest "$WEB_REPO:$SHORT_SHA" "$WORKSPACE@tmp/taskflow-web.digest"
                        docker push "$WEB_REPO:latest"

                        if [ "$IS_MAIN_BRANCH" = "true" ]; then
                            docker tag "$POSTGRES_IMAGE" "$DB_REPO:16"
                            docker tag "$POSTGRES_IMAGE" "$DB_REPO:latest"

                            docker push "$DB_REPO:16"
                            docker push "$DB_REPO:latest"
                        fi
                    '''
                }
            }
        }

        stage('Trigger Azure CD') {
            when {
                expression {
                    env.IS_MAIN_BRANCH == 'true' && currentBuild.currentResult == 'SUCCESS'
                }
            }
            steps {
                build(
                    job: 'taskflow-cd',
                    wait: false,
                    quietPeriod: 0,
                    parameters: [
                        string(
                            name: 'AZURE_REVIEWED_SHA',
                            value: sh(script: 'git rev-parse HEAD', returnStdout: true).trim()
                        ),
                        string(
                            name: 'AZURE_API_DIGEST',
                            value: sh(
                                script: 'cat "$WORKSPACE@tmp/taskflow-api.digest"',
                                returnStdout: true
                            ).trim()
                        ),
                        string(
                            name: 'AZURE_WEB_DIGEST',
                            value: sh(
                                script: 'cat "$WORKSPACE@tmp/taskflow-web.digest"',
                                returnStdout: true
                            ).trim()
                        )
                    ]
                )
                echo 'Queued taskflow-cd.'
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

            Images pushed successfully.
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
