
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
        POSTGRES_IMAGE = 'postgres:16'
    }

    stages {

        stage('Checkout') {
            steps {
                script {
                    def scmVars = checkout scm

                    env.FULL_SHA = sh(
                        script: 'git rev-parse HEAD',
                        returnStdout: true
                    ).trim()

                    env.SHORT_SHA = sh(
                        script: 'git rev-parse --short=7 HEAD',
                        returnStdout: true
                    ).trim()

                    env.API_REPO = "${env.DOCKERHUB_USER}/taskflow-backend"
                    env.WEB_REPO = "${env.DOCKERHUB_USER}/taskflow-frontend"
                    env.DB_REPO = "${env.DOCKERHUB_USER}/taskflow-postgres"

                    withEnv([
                        "CHECKED_OUT_BRANCH=${scmVars?.GIT_BRANCH ?: ''}"
                    ]) {
                        env.AZURE_BRANCH = sh(
                            script: 'sh deploy/azure/check-release-branch.sh',
                            returnStatus: true
                        ) == 0 ? 'true' : 'false'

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
                echo "Full commit: ${env.FULL_SHA}"
                echo "Azure authorized branch: ${env.AZURE_BRANCH}"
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
                            echo 'Terraform is not installed on the Jenkins agent.' >&2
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

        stage('Validate Azure Terraform') {
            steps {
                dir('terraform-azure') {
                    sh '''
                        set -eu

                        terraform fmt -check -recursive
                        terraform init -backend=false -input=false -lockfile=readonly
                        terraform validate
                    '''
                }
            }
        }

        stage('Test Application') {
            steps {
                sh 'bash deploy/azure/test-application.sh'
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

        stage('Pull PostgreSQL Image') {
            when {
                environment name: 'PUBLISH_LATEST', value: 'true'
            }

            steps {
                sh 'docker pull "$POSTGRES_IMAGE"'
            }
        }

        stage('Push Images to Docker Hub') {
            when {
                expression {
                    !env.CHANGE_ID &&
                    !env.CHANGE_BRANCH &&
                    !env.CHANGE_TARGET
                }
            }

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

                            docker tag "$POSTGRES_IMAGE" "$DB_REPO:16"
                            docker tag "$POSTGRES_IMAGE" "$DB_REPO:latest"

                            docker push "$DB_REPO:16"
                            docker push "$DB_REPO:latest"
                        fi
                    '''
                }
            }
        }

        stage('Build Azure Images') {
            when {
                environment name: 'AZURE_BRANCH', value: 'true'
            }

            steps {
                sh '''
                    set -eu

                    if [ "$(docker image inspect --format '{{.Os}}/{{.Architecture}}' "$API_REPO:$SHORT_SHA")" != linux/amd64 ]; then
                        echo 'Azure deployment requires an amd64 Linux Docker build agent.' >&2
                        exit 1
                    fi

                    docker tag "$API_REPO:$SHORT_SHA" "$API_REPO:azure-$FULL_SHA"

                    docker build --platform linux/amd64 \
                        -f frontend/Dockerfile.frontend \
                        --build-arg NEXT_PUBLIC_API_URL= \
                        -t "$WEB_REPO:azure-$FULL_SHA" \
                        frontend
                '''
            }
        }

        stage('Publish Azure Images') {
            when {
                environment name: 'AZURE_BRANCH', value: 'true'
            }

            steps {
                withCredentials([
                    usernamePassword(
                        credentialsId: 'taskflow-dockerhub-credentials',
                        usernameVariable: 'DH_USER',
                        passwordVariable: 'DH_TOKEN'
                    )
                ]) {
                    script {
                        def digests = sh(
                            script: 'bash deploy/azure/publish-images.sh',
                            returnStdout: true
                        ).trim().split('\\s+')

                        if (
                            digests.size() != 2 ||
                            !digests.every {
                                it ==~ /sha256:[a-f0-9]{64}/
                            }
                        ) {
                            error('Could not verify both published Azure image digests.')
                        }

                        env.AZURE_API_DIGEST = digests[0]
                        env.AZURE_WEB_DIGEST = digests[1]
                    }
                }
            }
        }

        // NEW: Automatically trigger the separate CD job
        stage('Trigger Azure CD') {
            when {
                expression {
                    env.AZURE_BRANCH == 'true'
                }
            }

            steps {
                script {
                    if (!env.FULL_SHA ||
                        !env.AZURE_API_DIGEST ||
                        !env.AZURE_WEB_DIGEST) {
                        error('Missing commit SHA or verified Azure image digests.')
                    }

                    echo """
                    ========================================
                       TRIGGERING TASKFLOW AZURE CD
                    ========================================

                    Commit: ${env.FULL_SHA}

                    Backend digest:
                    ${env.AZURE_API_DIGEST}

                    Frontend digest:
                    ${env.AZURE_WEB_DIGEST}

                    ========================================
                    """

                    build(
                        job: 'taskflow-cd',
                        wait: true,
                        propagate: true,
                        parameters: [
                            string(
                                name: 'AZURE_REVIEWED_SHA',
                                value: env.FULL_SHA
                            ),
                            string(
                                name: 'AZURE_API_DIGEST',
                                value: env.AZURE_API_DIGEST
                            ),
                            string(
                                name: 'AZURE_WEB_DIGEST',
                                value: env.AZURE_WEB_DIGEST
                            )
                        ]
                    )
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

            Commit: ${env.FULL_SHA}

            Backend:
            ${env.API_REPO}:${env.SHORT_SHA}

            Frontend:
            ${env.WEB_REPO}:${env.SHORT_SHA}

            Azure CD trigger completed if authorized.

            ========================================
            """
        }

        failure {
            echo 'TaskFlow Pro CI/CD pipeline failed. Check stage logs.'
        }

        always {
            sh '''
                docker image prune -f >/dev/null 2>&1 || true
            '''
        }
    }
}
