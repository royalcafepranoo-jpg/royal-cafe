"use client";

import "leaflet/dist/leaflet.css";

import { Layers, LocateFixed, MapPin, Search } from "lucide-react";
import { useCallback, useEffect, useRef, useState } from "react";

import { checkDeliveryEligibility, fetchPublicDeliveryZones } from "@/lib/api";
import { formatINR } from "@/lib/format";
import type { DeliveryCheckResponse, PublicDeliveryZone, RestaurantConfig } from "@/types/api";

export interface SuggestedAddress {
  addressLine1?: string;
  addressLine2?: string;
  city?: string;
  pincode?: string;
}

interface DeliveryMapPickerProps {
  restaurant: RestaurantConfig | null;
  latitude: number | null;
  longitude: number | null;
  onLocationChange: (
    lat: number,
    lng: number,
    check: DeliveryCheckResponse,
    searchedPlace?: string | null,
  ) => void;
  onAddressSuggested?: (suggested: SuggestedAddress) => void;
}

const ESRI_SATELLITE_URL =
  "https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}";
const ESRI_LABELS_URL =
  "https://services.arcgisonline.com/ArcGIS/rest/services/Reference/World_Boundaries_and_Places/MapServer/tile/{z}/{y}/{x}";

export default function DeliveryMapPicker({
  restaurant,
  latitude,
  longitude,
  onLocationChange,
  onAddressSuggested,
}: DeliveryMapPickerProps) {
  const mapContainerRef = useRef<HTMLDivElement | null>(null);
  const mapInstanceRef = useRef<import("leaflet").Map | null>(null);
  const pinLayerRef = useRef<import("leaflet").Marker | null>(null);
  const streetLayerRef = useRef<import("leaflet").TileLayer | null>(null);
  const satLayerRef = useRef<import("leaflet").TileLayer | null>(null);
  const satLabelsLayerRef = useRef<import("leaflet").TileLayer | null>(null);
  const autoRequestedRef = useRef(false);
  const manualOverrideRef = useRef(false);
  const searchedPlaceRef = useRef<string | null>(null);
  const [resolvedPlaceLabel, setResolvedPlaceLabel] = useState<string | null>(null);

  const [zones, setZones] = useState<PublicDeliveryZone[]>([]);
  const [mapStyle, setMapStyle] = useState<"satellite" | "street">("satellite");
  const [checkResult, setCheckResult] = useState<DeliveryCheckResponse | null>(null);
  const [checking, setChecking] = useState(false);
  const [detectingGps, setDetectingGps] = useState(false);
  const [gpsSourceLabel, setGpsSourceLabel] = useState<string | null>(null);
  const [searchText, setSearchText] = useState("");
  const [searching, setSearching] = useState(false);
  const [geoError, setGeoError] = useState<string | null>(null);

  const defaultLat = restaurant?.latitude ?? 33.091231;
  const defaultLng = restaurant?.longitude ?? 75.588394;

  const suggestAddressForCoords = useCallback(
    async (lat: number, lng: number, preferredPlace?: string | null) => {
      if (!onAddressSuggested) return;
      try {
        const qs = new URLSearchParams({
          lat: lat.toString(),
          lon: lng.toString(),
          format: "json",
          zoom: "14",
          addressdetails: "1",
        }).toString();
        const res = await fetch(`https://nominatim.openstreetmap.org/reverse?${qs}`);
        if (!res.ok) {
          if (preferredPlace) onAddressSuggested({ addressLine1: preferredPlace });
          return;
        }
        const data = (await res.json()) as {
          display_name?: string;
          address?: Record<string, string | undefined>;
        };
        const addr = data.address ?? {};
        // Always prefer the server/search resolved settlement (e.g. "Bhalra")
        // rather than letting OSM reverse-geocode replace it with a wrong hamlet like "Nagni".
        const settlement =
          preferredPlace?.trim() ||
          addr.village ||
          addr.town ||
          addr.hamlet ||
          addr.city ||
          data.display_name?.split(",")[0]?.trim();
        onAddressSuggested({
          addressLine1: settlement?.trim() || undefined,
          addressLine2:
            addr.county && addr.county !== settlement ? addr.county : undefined,
          city: addr.city ?? addr.town ?? addr.state_district ?? undefined,
          pincode: addr.postcode ?? undefined,
        });
      } catch {
        if (preferredPlace) {
          onAddressSuggested({ addressLine1: preferredPlace });
        }
      }
    },
    [onAddressSuggested],
  );

  const verifyCoords = useCallback(
    async (lat: number, lng: number) => {
      setChecking(true);
      setGeoError(null);
      try {
        const result = await checkDeliveryEligibility(lat, lng);
        const placeName = result.eligible
          ? searchedPlaceRef.current || result.delivery_place || result.zone_name
          : null;
        setCheckResult(result);
        setResolvedPlaceLabel(placeName ?? null);
        onLocationChange(lat, lng, result, searchedPlaceRef.current);
        if (result.eligible) {
          void suggestAddressRef.current(lat, lng, placeName);
        }
      } catch (err) {
        const fallback: DeliveryCheckResponse = {
          eligible: false,
          zone_id: null,
          zone_name: null,
          delivery_place: null,
          delivery_fee_paise: 0,
          min_order_paise: 0,
          estimated_delivery_minutes: null,
          reason: err instanceof Error ? err.message : "Could not verify delivery area.",
        };
        setCheckResult(fallback);
        setResolvedPlaceLabel(null);
        onLocationChange(lat, lng, fallback, null);
      } finally {
        setChecking(false);
      }
    },
    [onLocationChange],
  );

  const verifyCoordsRef = useRef(verifyCoords);
  verifyCoordsRef.current = verifyCoords;
  const suggestAddressRef = useRef(suggestAddressForCoords);
  suggestAddressRef.current = suggestAddressForCoords;

  useEffect(() => {
    fetchPublicDeliveryZones()
      .then(setZones)
      .catch(() => setZones([]));
  }, []);

  const placeOrMoveMarker = useCallback(async (lat: number, lng: number, panZoom = false) => {
    const L = (await import("leaflet")).default;
    const map = mapInstanceRef.current;
    if (!map) return;

    if (panZoom) {
      map.setView([lat, lng], Math.max(map.getZoom(), 15));
    }

    if (pinLayerRef.current) {
      pinLayerRef.current.setLatLng([lat, lng]);
      return;
    }

    const pinIcon = L.divIcon({
      className: "",
      html: '<div style="width:22px;height:22px;border-radius:9999px;background:#B45309;border:3px solid #FFFFFF;box-shadow:0 2px 6px rgba(0,0,0,0.45)"></div>',
      iconSize: [22, 22],
      iconAnchor: [11, 11],
    });
    const marker = L.marker([lat, lng], { icon: pinIcon, draggable: true }).addTo(map);
    marker.on("dragend", () => {
      manualOverrideRef.current = true;
      searchedPlaceRef.current = null;
      setGpsSourceLabel(null);
      const pos = marker.getLatLng();
      void verifyCoordsRef.current(pos.lat, pos.lng);
    });
    pinLayerRef.current = marker;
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
      const streetUrl =
        provider === "mapbox" && apiKey
          ? `https://api.mapbox.com/styles/v1/mapbox/streets-v12/tiles/{z}/{x}/{y}?access_token=${encodeURIComponent(apiKey)}`
          : "https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png";

      const streetLayer = L.tileLayer(streetUrl, {
        attribution: "&copy; OpenStreetMap contributors",
        maxZoom: 19,
      });
      const satLayer = L.tileLayer(ESRI_SATELLITE_URL, {
        attribution: "Tiles &copy; Esri",
        maxZoom: 19,
      });
      const satLabelsLayer = L.tileLayer(ESRI_LABELS_URL, {
        maxZoom: 19,
        opacity: 0.9,
      });

      streetLayerRef.current = streetLayer;
      satLayerRef.current = satLayer;
      satLabelsLayerRef.current = satLabelsLayer;

      if (mapStyle === "satellite") {
        satLayer.addTo(map);
        satLabelsLayer.addTo(map);
      } else {
        streetLayer.addTo(map);
      }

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
        const radiusLabel = zone.corridor_radius_meters ?? 100;
        const tooltip = isRoad
          ? `${zone.name} · Road + ${radiusLabel}m · Delivery ${formatINR(zone.delivery_fee_paise)}`
          : `${zone.name} · Delivery ${formatINR(zone.delivery_fee_paise)}`;
        L.polygon(latLngRings, {
          color: isRoad ? "#10B981" : "#B45309",
          weight: 2,
          fillColor: isRoad ? "#10B981" : "#B45309",
          fillOpacity: isRoad ? 0.22 : 0.14,
        })
          .bindTooltip(tooltip)
          .addTo(map);

        if (isRoad && zone.route_coordinates && zone.route_coordinates.length >= 2) {
          const routeLatLngs = zone.route_coordinates.map(
            ([lng, lat]) => [lat, lng] as [number, number],
          );
          L.polyline(routeLatLngs, {
            color: "#059669",
            weight: 4,
            opacity: 0.95,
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

      map.on("click", (e: import("leaflet").LeafletMouseEvent) => {
        manualOverrideRef.current = true;
        searchedPlaceRef.current = null;
        setGpsSourceLabel(null);
        void placeOrMoveMarker(e.latlng.lat, e.latlng.lng, false);
        void verifyCoordsRef.current(e.latlng.lat, e.latlng.lng);
      });

      mapInstanceRef.current = map;

      if (latitude !== null && longitude !== null) {
        await placeOrMoveMarker(latitude, longitude, false);
      }
    }

    void initMap();

    return () => {
      destroyed = true;
      if (mapInstanceRef.current) {
        mapInstanceRef.current.remove();
        mapInstanceRef.current = null;
        pinLayerRef.current = null;
        streetLayerRef.current = null;
        satLayerRef.current = null;
        satLabelsLayerRef.current = null;
      }
    };
    // Intentionally keep map instance alive across pin/layer updates.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [zones, restaurant, defaultLat, defaultLng, placeOrMoveMarker]);

  useEffect(() => {
    const map = mapInstanceRef.current;
    const street = streetLayerRef.current;
    const sat = satLayerRef.current;
    const labels = satLabelsLayerRef.current;
    if (!map || !street || !sat || !labels) return;

    if (mapStyle === "satellite") {
      if (map.hasLayer(street)) map.removeLayer(street);
      if (!map.hasLayer(sat)) sat.addTo(map);
      if (!map.hasLayer(labels)) labels.addTo(map);
    } else {
      if (map.hasLayer(sat)) map.removeLayer(sat);
      if (map.hasLayer(labels)) map.removeLayer(labels);
      if (!map.hasLayer(street)) street.addTo(map);
    }
  }, [mapStyle]);

  useEffect(() => {
    if (latitude !== null && longitude !== null) {
      void placeOrMoveMarker(latitude, longitude, false);
    }
  }, [latitude, longitude, placeOrMoveMarker]);

  const applyPinAndVerify = useCallback(
    async (lat: number, lng: number, { fromAutoGps = false } = {}) => {
      await placeOrMoveMarker(lat, lng, true);
      if (fromAutoGps) {
        setGpsSourceLabel("Using your current GPS location (tap or drag pin to change)");
      }
      await verifyCoordsRef.current(lat, lng);
    },
    [placeOrMoveMarker],
  );

  // Automatically grab current GPS location once on Delivery checkout until the user pins manually.
  useEffect(() => {
    if (autoRequestedRef.current) return;
    if (latitude !== null || longitude !== null) return;
    if (typeof navigator === "undefined" || !navigator.geolocation) return;

    autoRequestedRef.current = true;
    setDetectingGps(true);
    navigator.geolocation.getCurrentPosition(
      (pos) => {
        setDetectingGps(false);
        if (manualOverrideRef.current) return;
        void applyPinAndVerify(pos.coords.latitude, pos.coords.longitude, { fromAutoGps: true });
      },
      () => {
        setDetectingGps(false);
      },
      { enableHighAccuracy: true, timeout: 8000, maximumAge: 60000 },
    );
  }, [latitude, longitude, applyPinAndVerify]);

  const handleUseCurrentLocation = () => {
    setGeoError(null);
    if (!navigator.geolocation) {
      setGeoError("Location access is not supported in this browser. Tap on the map instead.");
      return;
    }
    setDetectingGps(true);
    navigator.geolocation.getCurrentPosition(
      (pos) => {
        setDetectingGps(false);
        manualOverrideRef.current = true;
        searchedPlaceRef.current = null;
        void applyPinAndVerify(pos.coords.latitude, pos.coords.longitude, { fromAutoGps: true });
      },
      () => {
        setDetectingGps(false);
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
      const results = (await res.json()) as Array<{
        lat: string;
        lon: string;
        display_name?: string;
      }>;
      if (results.length > 0) {
        manualOverrideRef.current = true;
        searchedPlaceRef.current =
          results[0].display_name?.split(",")[0]?.trim() || searchText.trim();
        setGpsSourceLabel(null);
        await applyPinAndVerify(Number(results[0].lat), Number(results[0].lon));
        return;
      }

      // Fallback to GeoNames search so rural Indian villages missing in OSM (e.g. Bhalra) resolve cleanly.
      const geoUrl = `https://geocoding-api.open-meteo.com/v1/search?${new URLSearchParams({
        name: searchText.trim(),
        count: "5",
        language: "en",
        format: "json",
      }).toString()}`;
      const geoRes = await fetch(geoUrl);
      const geoData = (await geoRes.json()) as {
        results?: Array<{
          name: string;
          latitude: number;
          longitude: number;
          country_code?: string;
        }>;
      };
      const match =
        (geoData.results ?? []).find((r) => r.country_code === "IN") ??
        (geoData.results ?? [])[0];
      if (!match) {
        setGeoError("Address not found on map. Try a nearby landmark or tap directly on the map.");
        return;
      }
      manualOverrideRef.current = true;
      searchedPlaceRef.current = searchText.trim();
      setGpsSourceLabel(null);
      await applyPinAndVerify(match.latitude, match.longitude);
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
          <span>{detectingGps ? "Locating..." : "Use GPS"}</span>
        </button>
      </div>

      <div className="relative">
        <div
          ref={mapContainerRef}
          className="h-64 w-full overflow-hidden rounded-xl border border-brand-border bg-stone-100"
        />
        <div className="absolute right-2.5 top-2.5 z-[500] inline-flex overflow-hidden rounded-lg border border-black/15 bg-white/95 shadow-md backdrop-blur">
          <button
            type="button"
            onClick={() => setMapStyle("satellite")}
            className={`inline-flex items-center gap-1 px-2.5 py-1.5 text-xs font-semibold transition-colors ${
              mapStyle === "satellite"
                ? "bg-brand-ink text-white"
                : "text-brand-ink hover:bg-black/5"
            }`}
          >
            <Layers className="h-3.5 w-3.5" aria-hidden="true" />
            <span>Satellite</span>
          </button>
          <button
            type="button"
            onClick={() => setMapStyle("street")}
            className={`px-2.5 py-1.5 text-xs font-semibold transition-colors ${
              mapStyle === "street"
                ? "bg-brand-ink text-white"
                : "text-brand-ink hover:bg-black/5"
            }`}
          >
            Map
          </button>
        </div>
      </div>

      <p className="flex items-center gap-1.5 text-xs text-brand-muted">
        <MapPin className="h-3.5 w-3.5 shrink-0 text-brand-accent" aria-hidden="true" />
        <span>
          {detectingGps && latitude === null
            ? "Detecting your current GPS location..."
            : gpsSourceLabel
              ? `${gpsSourceLabel} (${latitude?.toFixed(5)}, ${longitude?.toFixed(5)})`
              : latitude !== null && longitude !== null
                ? `Pinned at ${latitude.toFixed(5)}, ${longitude.toFixed(5)} (drag pin or tap map to adjust)`
                : zones.some((z) => z.zone_type === "ROAD_CORRIDOR")
                  ? "Allow GPS or tap along a highlighted delivery road (within 100m) to set your pin."
                  : "Allow GPS or tap anywhere inside the shaded delivery zone on the map."}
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
              Delivery place:{" "}
              <strong>
                {resolvedPlaceLabel || checkResult.delivery_place || checkResult.zone_name}
              </strong>
              {checkResult.zone_name &&
              (resolvedPlaceLabel || checkResult.delivery_place || "").toLowerCase() !==
                checkResult.zone_name.toLowerCase()
                ? ` (via ${checkResult.zone_name} road)`
                : ""}
              {" · Delivery fee "}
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
