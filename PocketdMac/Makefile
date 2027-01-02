# XcodeGen is the source of truth. Keep build products out of the checkout.
DD ?= $(HOME)/Library/Developer/Xcode/DerivedData/PocketdMac
SPM ?= $(DD)/SourcePackages
XCB = xcodebuild -project PocketdMac.xcodeproj -scheme PocketdMac \
      -destination 'platform=macOS,arch=arm64' -derivedDataPath "$(DD)" \
      -clonedSourcePackagesDirPath "$(SPM)" -jobs 6 -skipMacroValidation ONLY_ACTIVE_ARCH=YES

.PHONY: build project test release run
build: project
	$(XCB) -configuration Debug build

project:
	xcodegen generate

test: project
	$(XCB) -configuration Debug test

release: project
	$(XCB) -configuration Release CODE_SIGNING_ALLOWED=NO build

run: build
	open "$(DD)/Build/Products/Debug/Pocketd.app"
