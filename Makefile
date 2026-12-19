.PHONY: app run test

app:
	./Scripts/build-app.sh

run: app
	open dist/Readle.app

test:
	swift test
