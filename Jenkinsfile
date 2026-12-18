pipeline {
    agent { label 'built-in || mac' }
    options {
        disableConcurrentBuilds()
        skipDefaultCheckout()
    }
    triggers { pollSCM('* * * * *') }
    stages {
        stage('Checkout main') {
            steps {
                checkout scm
                sh 'git rev-parse --verify origin/main^{commit} | grep -Fx "$(git rev-parse HEAD)"'
            }
        }
        stage('Archive and export IPA') {
    steps {
        sh 'bash ci/build-ipa.sh'
        archiveArtifacts artifacts: 'dist/PetiteCamera.ipa', fingerprint: true
        sh 'echo "下载地址: ${BUILD_URL}artifact/dist/PetiteCamera.ipa"'
    }
        }
    }
}
