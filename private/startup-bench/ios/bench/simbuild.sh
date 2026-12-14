#!/bin/zsh
SP=${SP:?set SP to a folder with simpleperf tools}; export PATH=$SP/bin:$PATH
cd ~/Desktop/code/rn-startup-ios/private/helloworld/ios && xcodebuild -workspace HelloWorld.xcworkspace -scheme HelloWorld -configuration Release -sdk iphonesimulator -destination 'platform=iOS Simulator,id=41D19797-8052-4D6C-93DA-43E4DBED6EC0' -derivedDataPath ~/Desktop/code/rn-startup/ios/dd-rn-sim PRODUCT_BUNDLE_IDENTIFIER=dev.launchbench.rn build > ~/Desktop/code/rn-startup/ios/build-rn-sim.log 2>&1; echo build exit $?; grep "error:" ~/Desktop/code/rn-startup/ios/build-rn-sim.log | head -5
