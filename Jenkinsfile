pipeline {
    agent { label 'rootless-docker' }

    options {
        timestamps()
        disableConcurrentBuilds()
        skipDefaultCheckout()
        timeout(time: 30, unit: 'MINUTES')
    }

    triggers {
        // Check GitHub for new commits every minute.
        pollSCM('* * * * *')
    }

    environment {
        DOCKER_HOST = 'unix:///run/user/1001/docker.sock'
        DOCKER_BUILDKIT = '1'
        API_REPO = 'hirukshanan/taskflow-backend'
        WEB_REPO = 'hirukshanan/taskflow-frontend'
    }

    stages {
        stage('Checkout') {
            steps {
                script {
                    def checkoutVars = checkout scm
                    def branchName = env.BRANCH_NAME ?:
                        checkoutVars.GIT_LOCAL_BRANCH ?:
                        checkoutVars.GIT_BRANCH

                    def mainBranchNames = [
                        'main',
                        'origin/main',
                        'refs/heads/main',
                        'refs/remotes/origin/main'
                    ]

                    env.IS_MAIN_BRANCH = (
                        !env.CHANGE_ID && mainBranchNames.contains(branchName)
                    ).toString()

                    env.FULL_SHA = sh(
                        script: 'git rev-parse HEAD',
                        returnStdout: true
                    ).trim()
                }
            }
        }

        stage('Build Images') {
            when {
                expression { env.IS_MAIN_BRANCH == 'true' }
            }
            steps {
                sh '''
                    set -eu
                    docker build -f backend/Dockerfile.backend -t "$API_REPO:$FULL_SHA" .
                    docker build -f frontend/Dockerfile.frontend --build-arg NEXT_PUBLIC_API_URL= -t "$WEB_REPO:$FULL_SHA" frontend
                '''
            }
        }

        stage('Push Images to Docker Hub') {
            when {
                expression { env.IS_MAIN_BRANCH == 'true' }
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
                            returnStdout: true,
                            script: '''
                                set +x
                                set -eu

                                mkdir -p "$WORKSPACE@tmp"
                                DOCKER_CONFIG=$(mktemp -d "$WORKSPACE@tmp/docker-config.XXXXXXXX")
                                export DOCKER_CONFIG
                                trap 'rm -rf -- "$DOCKER_CONFIG"' EXIT

                                printf '%s\\n' "$DH_TOKEN" |
                                    docker login -u "$DH_USER" --password-stdin >&2

                                push_image() {
                                    output=$(docker push "$1") || return 1
                                    printf '%s\\n' "$output" >&2
                                    printf '%s\\n' "$output" |
                                        awk '$2 == "digest:" && $4 == "size:" { digest = $3 } END { print digest }'
                                }

                                push_image "$API_REPO:$FULL_SHA"
                                push_image "$WEB_REPO:$FULL_SHA"
                            '''
                        ).trim().readLines()

                        if (digests.size() != 2 ||
                            !(digests[0] ==~ /sha256:[a-f0-9]{64}/) ||
                            !(digests[1] ==~ /sha256:[a-f0-9]{64}/)) {
                            error('Could not read both Docker Hub image digests.')
                        }

                        env.AZURE_API_DIGEST = digests[0]
                        env.AZURE_WEB_DIGEST = digests[1]
                    }
                }
            }
        }

        stage('Trigger CD') {
            when {
                expression { env.IS_MAIN_BRANCH == 'true' }
            }
            steps {
                build(
                    job: 'taskflow-cd',
                    wait: false,
                    parameters: [
                        string(name: 'AZURE_REVIEWED_SHA', value: env.FULL_SHA),
                        string(name: 'AZURE_API_DIGEST', value: env.AZURE_API_DIGEST),
                        string(name: 'AZURE_WEB_DIGEST', value: env.AZURE_WEB_DIGEST)
                    ]
                )
            }
        }
    }
}
