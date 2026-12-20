pipeline {
    agent { label 'built-in || mac' }

    options {
        disableConcurrentBuilds()
        skipDefaultCheckout()
        buildDiscarder(logRotator(numToKeepStr: '30'))
        timeout(time: 60, unit: 'MINUTES')
    }

    environment {
        RBENV_ROOT = "${env.HOME}/.rbenv"
        PATH = "${env.HOME}/.rbenv/shims:/opt/homebrew/bin:/opt/homebrew/sbin:${env.PATH}"
        LANG = 'en_US.UTF-8'
        LC_ALL = 'en_US.UTF-8'
        BUNDLE_FROZEN = 'true'
        FASTLANE_SKIP_UPDATE_CHECK = '1'
        IPA_OUTPUT_DIR = "${env.HOME}/IPA/PetiteCamera"
    }

    triggers {
        pollSCM('* * * * *')
    }

    stages {
        stage('Checkout main') {
            steps {
                checkout scm

                sh '''
                    set -eu
                    test "$(git rev-parse HEAD)" = "$(git rev-parse --verify 'origin/main^{commit}')"
                    git log -1 --oneline
                '''
            }
        }

        stage('Check Environment') {
            steps {
                sh '''
                    set -eu

                    echo "========== Jenkins =========="
                    whoami
                    pwd
                    echo "构建编号：$BUILD_NUMBER"
                    echo "工作目录：$WORKSPACE"

                    echo "========== Ruby =========="
                    rbenv --version
                    rbenv version
                    ruby -v
                    rbenv which ruby

                    ruby -e 'abort "Ruby version mismatch" unless RUBY_VERSION == File.read(".ruby-version").strip'

                    echo "========== Bundler =========="
                    bundle -v

                    echo "========== Xcode =========="
                    xcode-select -p
                    xcodebuild -version
                '''
            }
        }

        stage('Install Dependencies') {
            steps {
                sh '''
                    set -eu
                    bundle check || bundle install --retry 3
                    bundle exec fastlane --version
                '''
            }
        }

        stage('Build IPA') {
            steps {
                sh '''
                    set -eu
                    rm -f dist/PetiteCamera.ipa
                    bundle exec fastlane ios adhoc_gym
                    test -s dist/PetiteCamera.ipa
                '''
            }
        }

        stage('Archive IPA') {
            steps {
                archiveArtifacts(
                    artifacts: 'dist/PetiteCamera.ipa',
                    fingerprint: true
                )

                echo "IPA 下载地址：${env.BUILD_URL}artifact/dist/PetiteCamera.ipa"
            }
        }
    }

    post {
        success {
            echo "构建成功：${env.JOB_NAME} #${env.BUILD_NUMBER}"
        }

        failure {
            echo "构建失败：${env.BUILD_URL}console"
        }

        aborted {
            echo '构建已取消或超时'
        }

        always {
            echo '本次自动化构建结束'
        }
    }
}