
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
                        gitBranch.replaceFirst(
                            /^(refs\/heads\/|(?:refs\/remotes\/)?[^\/]+\/)/,
                            ''
                        ) ?: checkoutVars.GIT_LOCAL_BRANCH
                    )

                    env.IS_PR_BUILD = (
                        env.CHANGE_ID != null && env.CHANGE_ID != ''
                    ).toString()

                    env.IS_MAIN_BRANCH = (
                        branchName == 'main' &&
                        env.IS_PR_BUILD == 'false'
                    ).toString()

                    env.FULL_SHA = sh(
                        script: 'git rev-parse HEAD',
                        returnStdout: true
                    ).trim()

                    env.SHORT_SHA = sh(
                        script: 'git rev-parse --short=7 HEAD',
                        returnStdout: true
                    ).trim()

                    env.AZURE_TAG = "azure-${env.FULL_SHA}"

                    env.API_REPO = "${env.DOCKERHUB_USER}/taskflow-backend"
                    env.WEB_REPO = "${env.DOCKERHUB_USER}/taskflow-frontend"
                    env.DB_REPO = "${env.DOCKERHUB_USER}/taskflow-postgres"
                }

                echo "Building commit: ${env.FULL_SHA}"
                echo "Main branch: ${env.IS_MAIN_BRANCH}"
                echo "Azure image tag: ${env.AZURE_TAG}"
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

        stage('Build Azure Images') {
            when {
                expression {
                    env.IS_MAIN_BRANCH == 'true'
                }
            }

            steps {
                sh '''
                    set -eu

                    echo 'Preparing Azure backend image...'

                    docker tag \
                        "$API_REPO:$SHORT_SHA" \
                        "$API_REPO:$AZURE_TAG"

                    echo 'Building Azure frontend image...'

                    docker build \
                        -f frontend/Dockerfile.frontend \
                        --build-arg NEXT_PUBLIC_API_URL= \
                        -t "$WEB_REPO:$AZURE_TAG" \
                        frontend

                    echo 'Azure images prepared successfully.'
                '''
            }
        }

        stage('Pull PostgreSQL Image') {
            when {
                expression {
                    env.IS_MAIN_BRANCH == 'true'
                }
            }

            steps {
                sh '''
                    set -eu
                    docker pull "$POSTGRES_IMAGE"
                '''
            }
        }

        stage('Push Images to Docker Hub') {
            when {
                expression {
                    env.IS_PR_BUILD == 'false'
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
                        set +x
                        set -eu

                        mkdir -p "$WORKSPACE@tmp"

                        export DOCKER_CONFIG=$(mktemp -d "$WORKSPACE@tmp/docker-config.XXXXXXXX")

                        trap 'docker logout >/dev/null 2>&1 || true; rm -rf "$DOCKER_CONFIG"' EXIT

                        printf '%s\\n' "$DH_TOKEN" |
                            docker login \
                                -u "$DH_USER" \
                                --password-stdin

                        echo 'Pushing local application images...'

                        docker push "$API_REPO:$SHORT_SHA"
                        docker push "$WEB_REPO:$SHORT_SHA"

                        if [ "$IS_MAIN_BRANCH" = "true" ]; then

                            echo 'Publishing latest images...'

                            docker tag \
                                "$API_REPO:$SHORT_SHA" \
                                "$API_REPO:latest"

                            docker tag \
                                "$WEB_REPO:$SHORT_SHA" \
                                "$WEB_REPO:latest"

                            docker push "$API_REPO:latest"
                            docker push "$WEB_REPO:latest"

                            echo 'Publishing PostgreSQL images...'

                            docker tag \
                                "$POSTGRES_IMAGE" \
                                "$DB_REPO:16"

                            docker tag \
                                "$POSTGRES_IMAGE" \
                                "$DB_REPO:latest"

                            docker push "$DB_REPO:16"
                            docker push "$DB_REPO:latest"
                        fi
                    '''
                }
            }
        }

        stage('Push Azure Images and Capture Digests') {
            when {
                expression {
                    env.IS_MAIN_BRANCH == 'true'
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
                        set +x
                        set -eu

                        mkdir -p "$WORKSPACE@tmp"

                        export DOCKER_CONFIG=$(mktemp -d "$WORKSPACE@tmp/docker-config.XXXXXXXX")

                        trap 'docker logout >/dev/null 2>&1 || true; rm -rf "$DOCKER_CONFIG"' EXIT

                        printf '%s\\n' "$DH_TOKEN" |
                            docker login \
                                -u "$DH_USER" \
                                --password-stdin

                        rm -f \
                            "$WORKSPACE@tmp/taskflow-azure-api.digest" \
                            "$WORKSPACE@tmp/taskflow-azure-web.digest"

                        push_and_record_digest() {
                            image="$1"
                            digest_file="$2"

                            echo "Pushing $image"

                            push_output=$(docker push "$image") || return 1

                            printf '%s\\n' "$push_output"

                            digest=$(printf '%s\\n' "$push_output" |
                                awk '
                                    $2 == "digest:" && $4 == "size:" {
                                        digest = $3
                                    }
                                    END {
                                        print digest
                                    }
                                ')

                            if ! printf '%s\\n' "$digest" |
                                grep -Eq '^sha256:[a-f0-9]{64}$'; then

                                echo "Could not read image digest for $image" >&2
                                return 1
                            fi

                            printf '%s\\n' "$digest" > "$digest_file"

                            echo "Recorded digest: $digest"
                        }

                        push_and_record_digest \
                            "$API_REPO:$AZURE_TAG" \
                            "$WORKSPACE@tmp/taskflow-azure-api.digest"

                        push_and_record_digest \
                            "$WEB_REPO:$AZURE_TAG" \
                            "$WORKSPACE@tmp/taskflow-azure-web.digest"

                        echo 'Azure images published successfully.'
                    '''
                }
            }
        }

        stage('Validate Azure Release') {
            when {
                expression {
                    env.IS_MAIN_BRANCH == 'true'
                }
            }

            steps {
                script {
                    env.AZURE_API_DIGEST = sh(
                        script: 'cat "$WORKSPACE@tmp/taskflow-azure-api.digest"',
                        returnStdout: true
                    ).trim()

                    env.AZURE_WEB_DIGEST = sh(
                        script: 'cat "$WORKSPACE@tmp/taskflow-azure-web.digest"',
                        returnStdout: true
                    ).trim()

                    if (!(env.FULL_SHA ==~ /[a-f0-9]{40}/)) {
                        error('Invalid Git commit SHA.')
                    }

                    if (!(env.AZURE_API_DIGEST ==~ /sha256:[a-f0-9]{64}/)) {
                        error('Invalid Azure backend image digest.')
                    }

                    if (!(env.AZURE_WEB_DIGEST ==~ /sha256:[a-f0-9]{64}/)) {
                        error('Invalid Azure frontend image digest.')
                    }

                    echo "Azure commit: ${env.FULL_SHA}"
                    echo "Backend digest: ${env.AZURE_API_DIGEST}"
                    echo "Frontend digest: ${env.AZURE_WEB_DIGEST}"
                }
            }
        }

        stage('Trigger Azure CD') {
            when {
                expression {
                    env.IS_MAIN_BRANCH == 'true' &&
                    currentBuild.currentResult == 'SUCCESS'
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

                echo 'Azure CD pipeline queued successfully.'
            }
        }
    }

    post {
        success {
            script {
                echo """
                ========================================
                     TASKFLOW PRO CI SUCCESS
                ========================================

                Commit: ${env.FULL_SHA}

                Backend: ${env.API_REPO}:${env.SHORT_SHA}
                Frontend: ${env.WEB_REPO}:${env.SHORT_SHA}

                ========================================
                """

                if (env.IS_MAIN_BRANCH == 'true') {
                    echo """
                    Azure Backend:
                    ${env.API_REPO}:${env.AZURE_TAG}@${env.AZURE_API_DIGEST}

                    Azure Frontend:
                    ${env.WEB_REPO}:${env.AZURE_TAG}@${env.AZURE_WEB_DIGEST}

                    Azure CD pipeline has been queued.
                    Check taskflow-cd for deployment status.
                    """
                }
            }
        }

        failure {
            echo 'TaskFlow Pro CI pipeline failed. Check stage logs.'
        }

        aborted {
            echo 'TaskFlow Pro CI pipeline was aborted.'
        }

        always {
            sh '''
                docker image prune -f >/dev/null 2>&1 || true
            '''
        }
    }
}
