//
//  Player.swift
//  scrobble.up
//
//  Created by Liam Smith-Gales on 1/14/26.
//

struct TrackFavoriteState {
	var local: Bool = false
	var lastFm: Bool = false
	var listenBrainz: Bool = false
	var appleMusic: Bool = false

	var isFavoritedOnAnyService: Bool {
		lastFm || listenBrainz || appleMusic || local
	}
}
