// The iPhone half of the ad consent bridge. The Android half is
// android/build/src/com/godot/game/IdleEliteConsent.java. Both have the same singleton
// name, methods and signal, so scripts/monetization/ad_bonus.gd treats them alike.
//
// Google's User Messaging Platform owns consent and decides who must be asked. Never
// infer consent locally. Rebuild with scripts/ios/build-native-plugin.sh.

#include "core/config/engine.h"
#include "core/object/class_db.h"
#include "core/os/os.h"

#import <GoogleMobileAds/GoogleMobileAds.h>
#import <UserMessagingPlatform/UserMessagingPlatform.h>

class IdleEliteConsent : public Object {
	GDCLASS(IdleEliteConsent, Object);

	bool busy = false;

	void finish(NSError *error) {
		busy = false;
		UMPConsentInformation *information = UMPConsentInformation.sharedInstance;
		// Deferred, so the game never runs inside one of Google's callbacks.
		call_deferred(SNAME("emit_signal"), SNAME("consent_finished"),
				(bool)information.canRequestAds,
				information.privacyOptionsRequirementStatus == UMPPrivacyOptionsRequirementStatusRequired,
				String::utf8(error == nil ? "" : error.localizedDescription.UTF8String));
	}

protected:
	static void _bind_methods() {
		ClassDB::bind_method(D_METHOD("request_consent"), &IdleEliteConsent::request_consent);
		ClassDB::bind_method(D_METHOD("show_privacy_options"), &IdleEliteConsent::show_privacy_options);
		ADD_SIGNAL(MethodInfo("consent_finished",
				PropertyInfo(Variant::BOOL, "can_request"),
				PropertyInfo(Variant::BOOL, "options_required"),
				PropertyInfo(Variant::STRING, "error")));
	}

public:
	void request_consent() {
		if (busy) {
			return;
		}
		busy = true;
		// The App Store listing says this app does not track players, so every ad stays
		// non-personalized whatever the player chooses. Ads never load before this call.
		GADMobileAds.sharedInstance.requestConfiguration.publisherPrivacyPersonalizationState = GADPublisherPrivacyPersonalizationStateDisabled;
		// Apple also wants ads to fit the app's age rating, which is 13+.
		GADMobileAds.sharedInstance.requestConfiguration.maxAdContentRating = GADMaxAdContentRatingTeen;
		UMPRequestParameters *parameters = [[UMPRequestParameters alloc] init];
#ifdef DEBUG_ENABLED
		// See what players in Europe see: set this environment variable to 1 in the
		// simulator, or on an iPhone to the test device ID that Google's SDK logs.
		const String test_device = OS::get_singleton()->get_environment("IDLE_ELITE_CONSENT_EEA");
		if (!test_device.is_empty()) {
			parameters.debugSettings = [[UMPDebugSettings alloc] init];
			parameters.debugSettings.geography = UMPDebugGeographyEEA;
			parameters.debugSettings.testDeviceIdentifiers = @[ [NSString stringWithUTF8String:test_device.utf8().get_data()] ];
		}
#endif
		[UMPConsentInformation.sharedInstance
				requestConsentInfoUpdateWithParameters:parameters
									 completionHandler:^(NSError *update_error) {
										 if (update_error != nil) {
											 finish(update_error);
											 return;
										 }
										 [UMPConsentForm loadAndPresentIfRequiredFromViewController:nil
																				  completionHandler:^(NSError *form_error) {
																					  finish(form_error);
																				  }];
									 }];
	}

	void show_privacy_options() {
		if (busy) {
			return;
		}
		busy = true;
		[UMPConsentForm presentPrivacyOptionsFormFromViewController:nil
												  completionHandler:^(NSError *error) {
													  finish(error);
												  }];
	}
};

static IdleEliteConsent *consent = nullptr;

void idle_elite_consent_init() {
	consent = memnew(IdleEliteConsent);
	Engine::get_singleton()->add_singleton(Engine::Singleton("IdleEliteConsent", consent));
}

void idle_elite_consent_deinit() {
	Engine::get_singleton()->remove_singleton("IdleEliteConsent");
	memdelete(consent);
	consent = nullptr;
}
