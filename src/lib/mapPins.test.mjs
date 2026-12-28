import assert from 'node:assert'
import { visibleForZoom, capForZoom, insideBounds, neighbourhood } from './mapPins.js'

const listings = Array.from({ length: 60 }, (_, i) => ({ id: i, lat: 49 + i / 1000, lng: -123 }))

// The pile of overlapping price pills at city zoom is the whole reason this exists.
assert.ok(visibleForZoom(listings, 12).length < listings.length, 'city zoom must thin the pins')
assert.equal(visibleForZoom(listings, 17).length, listings.length, 'street zoom shows every home')

// More zoom never means fewer pins.
const counts = [10, 11, 12, 13, 14, 15, 16].map(z => visibleForZoom(listings, z).length)
assert.deepEqual(counts, [...counts].sort((a, b) => a - b), 'pin count rises with zoom')
assert.ok(counts.every(c => c <= listings.length), 'never invents pins')

// Striding, not slicing: a prefix would bunch the survivors in one corner.
const shown = visibleForZoom(listings, 12)
assert.notDeepEqual(shown, listings.slice(0, shown.length), 'subset must be spread, not a prefix')
assert.ok(shown[shown.length - 1].id > listings.length / 2, 'subset reaches the far end of the list')
assert.equal(new Set(shown.map(l => l.id)).size, shown.length, 'no duplicate pins')

// Even a short list can collide at city zoom.
assert.equal(visibleForZoom(listings.slice(0, 5), 11).length, 1)
assert.equal(capForZoom(20), Infinity)

// Dense neighborhoods must not draw several price pills in the same pixels.
const dense = Array.from({ length: 20 }, (_, id) => ({ id, lat: 49, lng: -123 }))
assert.equal(visibleForZoom(dense, 12, () => 'CA$500K').length, 1)
const separate = Array.from({ length: 4 }, (_, id) => ({ id, lat: 49, lng: -123 + id * 0.1 }))
assert.equal(visibleForZoom(separate, 12, () => 'CA$500K').length, 4)

// Brookswood is framed on its own; Vancouver is framed by its homes.
assert.deepEqual(neighbourhood({ bbox: [49.0547, -122.6896, 49.0947, -122.6496] }), [[49.0547, -122.6896], [49.0947, -122.6496]])
assert.equal(neighbourhood({ bbox: [49.198, -123.225, 49.317, -123.023] }), null)
assert.equal(neighbourhood({}), null)

console.log('mapPins: ok')


const view = [[49, -124], [50, -122]]
assert.ok(insideBounds({ lat: 49.5, lng: -123 }, view), 'a home on screen stays in the list')
assert.ok(!insideBounds({ lat: 48.9, lng: -123 }, view), 'a home south of the view leaves the list')
assert.ok(!insideBounds({ lat: 49.5, lng: -121 }, view), 'a home east of the view leaves the list')
