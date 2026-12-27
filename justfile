build:
    pkill -x Paste64 || [ "$?" -eq 1 ]
    bash build.sh

run: build
    open build/Paste64.app
