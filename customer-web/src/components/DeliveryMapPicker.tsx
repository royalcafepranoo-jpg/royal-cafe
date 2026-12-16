"use client";

import "leaflet/dist/leaflet.css";

import { LocateFixed, MapPin, Search } from "lucide-react";
import { useCallback, useEffect, useRef, useState } from "react";

import { checkDeliveryEligibility, fetchPublicDeliveryZones } from "@/lib/api";
import { formatINR } from "@/lib/format";
import type { DeliveryCheckResponse, PublicDeliveryZone, RestaurantConfig } from "@/types/api";

interface DeliveryMapPickerProps {
  restaurant: RestaurantConfig | null;
  latitude: number | null;
  longitude: number | null;
  onLocationChange: (lat: number, lng: number, check: DeliveryCheckResponse) => void;
}

export default function DeliveryMapPicker({
  restaurant,
  latitude,
  longitude,
  onLocationChange,
}: DeliveryMapPickerProps) {
  const mapContainerRef = useRef<HTMLDivElement | null>(null);
  const mapInstanceRef = useRef<import("leaflet").Map | null>(null);
  const pinLayerRef = useRef<import("leaflet").Marker | null>(null);

  const [zones, setZones] = useState<PublicDeliveryZone[]>([]);
  const [checkResult, setCheckResult] = useState<DeliveryCheckResponse | null>(null);
  const [checking, setChecking] = useState(false);
  const [searchText, setSearchText] = useState("");
  const [searching, setSearching] = useState(false);
  const [geoError, setGeoError] = useState<string | null>(null);

  const defaultLat = restaurant?.latitude ?? 12.9716;
  const defaultLng = restaurant?.longitude ?? 77.5946;

  const verifyCoords = useCallback(
    async (lat: number, lng: number) => {
      setChecking(true);
      setGeoError(null);
      try {
        const result = await checkDeliveryEligibility(lat, lng);
        setCheckResult(result);
        onLocationChange(lat, lng, result);
      } catch (err) {
        const fallback: DeliveryCheckResponse = {
          eligible: false,
          zone_id: null,
          zone_name: null,
          delivery_fee_paise: 0,
          min_order_paise: 0,
          estimated_delivery_minutes: null,
          reason: err instanceof Error ? err.message : "Could not verify delivery area.",
        };
        setCheckResult(fallback);
        onLocationChange(lat, lng, fallback);
      } finally {
        setChecking(false);
      }
    },
    [onLocationChange],
  );

  useEffect(() => {
    fetchPublicDeliveryZones()
      .then(setZones)
      .catch(() => setZones([]));
  }, []);

  useEffect(() => {
    let destroyed = false;

    async function initMap() {
      if (!mapContainerRef.current || mapInstanceRef.current) return;
      const L = (await import("leaflet")).default;
      if (destroyed || !mapContainerRef.current) return;

      const centerLat = latitude ?? defaultLat;
      const centerLng = longitude ?? defaultLng;

      const map = L.map(mapContainerRef.current, {
        center: [centerLat, centerLng],
        zoom: 13,
      });

      const provider = restaurant?.map_config?.provider ?? "osm";
      const apiKey = restaurant?.map_config?.public_api_key ?? "";
      const tileUrl =
        provider === "mapbox" && apiKey
          ? `https://api.mapbox.com/styles/v1/mapbox/streets-v12/tiles/{z}/{x}/{y}?access_token=${encodeURIComponent(apiKey)}`
          : "https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png";

      L.tileLayer(tileUrl, {
        attribution: "&copy; OpenStreetMap contributors",
        maxZoom: 19,
      }).addTo(map);

      // Restaurant location pin
      if (restaurant?.latitude && restaurant?.longitude) {
        const restIcon = L.divIcon({
          className: "",
          html: '<div style="width:16px;height:16px;border-radius:9999px;background:#1A1715;border:3px solid #FFFFFF;box-shadow:0 1px 4px rgba(0,0,0,0.4)"></div>',
          iconSize: [16, 16],
          iconAnchor: [8, 8],
        });
        L.marker([restaurant.latitude, restaurant.longitude], { icon: restIcon })
          .bindTooltip(restaurant.name)
          .addTo(map);
      }

      // Draw active delivery corridors / polygon boundaries
      for (const zone of zones) {
        const isRoad = zone.zone_type === "ROAD_CORRIDOR";
        const latLngRings = zone.boundary.coordinates.map((ring) =>
          ring.map(([lng, lat]) => [lat, lng] as [number, number]),
        );
        const radiusLabel = zone.corridor_radius_meters ?? 200;
        const tooltip = isRoad
          ? `${zone.name} · Road + ${radiusLabel}m · Delivery ${formatINR(zone.delivery_fee_paise)}`
          : `${zone.name} · Delivery ${formatINR(zone.delivery_fee_paise)}`;
        L.polygon(latLngRings, {
          color: isRoad ? "#047857" : "#B45309",
          weight: 2,
          fillColor: isRoad ? "#10B981" : "#B45309",
          fillOpacity: isRoad ? 0.16 : 0.1,
        })
          .bindTooltip(tooltip)
          .addTo(map);

        if (isRoad && zone.route_coordinates && zone.route_coordinates.length >= 2) {
          const routeLatLngs = zone.route_coordinates.map(
            ([lng, lat]) => [lat, lng] as [number, number],
          );
          L.polyline(routeLatLngs, {
            color: "#065F46",
            weight: 4,
            opacity: 0.9,
          }).addTo(map);
        }

        if (isRoad && zone.target_latitude != null && zone.target_longitude != null) {
          L.circleMarker([zone.target_latitude, zone.target_longitude], {
            radius: 6,
            color: "#FFFFFF",
            weight: 2,
            fillColor: "#047857",
            fillOpacity: 1,
          })
            .bindTooltip(`${zone.name} (marked place)`)
            .addTo(map);
        }
      }

      const placePin = (lat: number, lng: number) => {
        const pinIcon = L.divIcon({
          className: "",
          html: '<div style="width:22px;height:22px;border-radius:9999px;background:#B45309;border:3px solid #FFFFFF;box-shadow:0 2px 6px rgba(0,0,0,0.45)"></div>',
          iconSize: [22, 22],
          iconAnchor: [11, 11],
        });

        if (pinLayerRef.current) {
          pinLayerRef.current.setLatLng([lat, lng]);
        } else {
          const marker = L.marker([lat, lng], { icon: pinIcon, draggable: true }).addTo(map);
          marker.on("dragend", () => {
            const pos = marker.getLatLng();
            void verifyCoords(pos.lat, pos.lng);
          });
          pinLayerRef.current = marker;
        }
      };

      map.on("click", (e: import("leaflet").LeafletMouseEvent) => {
        placePin(e.latlng.lat, e.latlng.lng);
        void verifyCoords(e.latlng.lat, e.latlng.lng);
      });

      if (latitude !== null && longitude !== null) {
        placePin(latitude, longitude);
      }

      mapInstanceRef.current = map;
    }

    void initMap();

    return () => {
      destroyed = true;
      if (mapInstanceRef.current) {
        mapInstanceRef.current.remove();
        mapInstanceRef.current = null;
        pinLayerRef.current = null;
      }
    };
  }, [zones, restaurant, defaultLat, defaultLng, latitude, longitude, verifyCoords]);

  const movePinAndVerify = async (lat: number, lng: number) => {
    const L = (await import("leaflet")).default;
    const map = mapInstanceRef.current;
    if (map) {
      map.setView([lat, lng], 14);
      const pinIcon = L.divIcon({
        className: "",
        html: '<div style="width:22px;height:22px;border-radius:9999px;background:#B45309;border:3px solid #FFFFFF;box-shadow:0 2px 6px rgba(0,0,0,0.45)"></div>',
        iconSize: [22, 22],
        iconAnchor: [11, 11],
      });
      if (pinLayerRef.current) {
        pinLayerRef.current.setLatLng([lat, lng]);
      } else {
        const marker = L.marker([lat, lng], { icon: pinIcon, draggable: true }).addTo(map);
        marker.on("dragend", () => {
          const pos = marker.getLatLng();
          void verifyCoords(pos.lat, pos.lng);
        });
        pinLayerRef.current = marker;
      }
    }
    await verifyCoords(lat, lng);
  };

  const handleUseCurrentLocation = () => {
    setGeoError(null);
    if (!navigator.geolocation) {
      setGeoError("Location access is not supported in this browser. Tap on the map instead.");
      return;
    }
    navigator.geolocation.getCurrentPosition(
      (pos) => {
        void movePinAndVerify(pos.coords.latitude, pos.coords.longitude);
      },
      () => {
        setGeoError("Could not read GPS location. Please tap your delivery spot on the map.");
      },
      { enableHighAccuracy: true, timeout: 10000 },
    );
  };

  const handleAddressSearch = async () => {
    if (!searchText.trim()) return;
    setSearching(true);
    setGeoError(null);
    try {
      const params: Record<string, string> = {
        q: searchText.trim(),
        format: "json",
        limit: "1",
        countrycodes: "in",
      };
      if (restaurant?.latitude != null && restaurant?.longitude != null) {
        const d = 0.35;
        params.viewbox = [
          restaurant.longitude - d,
          restaurant.latitude + d,
          restaurant.longitude + d,
          restaurant.latitude - d,
        ].join(",");
      }
      const qs = new URLSearchParams(params).toString();
      const res = await fetch(`https://nominatim.openstreetmap.org/search?${qs}`);
      const results = (await res.json()) as Array<{ lat: string; lon: string }>;
      if (!results.length) {
        setGeoError("Address not found on map. Try a nearby landmark or tap directly on the map.");
        return;
      }
      await movePinAndVerify(Number(results[0].lat), Number(results[0].lon));
    } catch {
      setGeoError("Address lookup unavailable. Please tap your delivery spot directly on the map.");
    } finally {
      setSearching(false);
    }
  };

  return (
    <div className="space-y-3">
      <div className="flex flex-col gap-2 sm:flex-row">
        <div className="relative flex-1">
          <Search
            className="pointer-events-none absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-brand-muted"
            aria-hidden="true"
          />
          <input
            type="text"
            value={searchText}
            onChange={(e) => setSearchText(e.target.value)}
            onKeyDown={(e) => {
              if (e.key === "Enter") {
                e.preventDefault();
                void handleAddressSearch();
              }
            }}
            placeholder="Search street or landmark to drop pin..."
            className="min-h-[42px] w-full rounded-lg border border-brand-border pl-9 pr-3 text-xs sm:text-sm"
          />
        </div>

        <button
          type="button"
          disabled={searching}
          onClick={() => void handleAddressSearch()}
          className="min-h-[42px] rounded-lg border border-brand-border bg-white px-3.5 text-xs font-semibold text-brand-ink hover:bg-black/5"
        >
          {searching ? "Finding..." : "Find"}
        </button>

        <button
          type="button"
          onClick={handleUseCurrentLocation}
          className="inline-flex min-h-[42px] items-center justify-center gap-1.5 rounded-lg border border-brand-accent bg-amber-50/70 px-3.5 text-xs font-semibold text-brand-ink hover:bg-amber-100/70"
        >
          <LocateFixed className="h-3.5 w-3.5 text-brand-accent" aria-hidden="true" />
          <span>Use GPS</span>
        </button>
      </div>

      <div
        ref={mapContainerRef}
        className="h-64 w-full overflow-hidden rounded-xl border border-brand-border bg-stone-100"
      />

      <p className="flex items-center gap-1.5 text-xs text-brand-muted">
        <MapPin className="h-3.5 w-3.5 shrink-0 text-brand-accent" aria-hidden="true" />
        <span>
          {latitude !== null && longitude !== null
            ? `Pinned at ${latitude.toFixed(5)}, ${longitude.toFixed(5)} (drag pin or tap map to adjust)`
            : zones.some((z) => z.zone_type === "ROAD_CORRIDOR")
              ? "Tap along a highlighted delivery road (within 200m of the road) to set your pin."
              : "Tap anywhere inside the shaded delivery zone on the map to set your pin."}
        </span>
      </p>

      {geoError && (
        <div className="rounded-lg border border-amber-200 bg-amber-50 p-2.5 text-xs text-amber-950">
          {geoError}
        </div>
      )}

      {checking && (
        <p className="text-xs font-medium text-brand-muted">Checking delivery area eligibility...</p>
      )}

      {!checking && checkResult && (
        <div
          role="status"
          className={`rounded-lg border p-3 text-xs font-medium ${
            checkResult.eligible
              ? "border-emerald-200 bg-emerald-50 text-emerald-950"
              : "border-red-200 bg-red-50 text-red-900"
          }`}
        >
          {checkResult.eligible ? (
            <span>
              Delivery available in <strong>{checkResult.zone_name}</strong> · Delivery fee{" "}
              {formatINR(checkResult.delivery_fee_paise)} · Min order{" "}
              {formatINR(checkResult.min_order_paise)}
              {checkResult.estimated_delivery_minutes
                ? ` · ~${checkResult.estimated_delivery_minutes} mins`
                : ""}
            </span>
          ) : (
            <span>{checkResult.reason ?? "Selected location is outside our delivery area."}</span>
          )}
        </div>
      )}
    </div>
  );
}
