// grid-elements.js : the elements of the grid, one definition for the scene and the dock
//
// the levels, each its frame plus its children :
//   level 0 : sub-cube              one cube, SUB_SIZE
//   level 1 : node group            4 x 4 x 4 sub-cubes packed, one corner left out [ the door ], 63 + its frame
//   level 2 : formation             2 x 2 x 2 node groups at FIELD_SPACING, the gaps are the corridors, 8 x 63 = 504
//             its central void is one node group in size : the ghost 9th slot, where the next level nests
//             [ data/md/archive/completed-coding-tasks/recursive-scale-navigation.md ]
// the two steps differ [ packed \ spaced, a child left out or none ] : each level states its own step.
// built once, at build time only : no per-frame element objects.


// === TOPOLOGY ===
const CUBE_SIZE = 140;
const SUB_SIZE = CUBE_SIZE / 4;
const FIELD_SPACING = CUBE_SIZE * 1.5;
const FORMATION_SPACING = FIELD_SPACING * 2;

// === CUBE GEOMETRY ===
const CUBE_POSITIONS = [
    [-1,-1,-1], [1,-1,-1], [-1,1,-1], [1,1,-1],
    [-1,-1,1], [1,-1,1], [-1,1,1], [1,1,1]
];

const MISSING_CORNERS = [
    {x:3,y:3,z:3}, {x:0,y:3,z:3}, {x:3,y:0,z:3}, {x:0,y:0,z:3},
    {x:3,y:3,z:0}, {x:0,y:3,z:0}, {x:3,y:0,z:0}, {x:0,y:0,z:0}
];

const CUTOUT_VERTEX = [6, 7, 5, 4, 2, 3, 1, 0];

const CUBE_FACES = [
    [0, 1, 2, 3], [4, 5, 6, 7], [0, 3, 7, 4],
    [1, 2, 6, 5], [3, 2, 6, 7], [0, 1, 5, 4]
];


// ======================================================
//  PRE-COMPUTED GEOMETRY TEMPLATES
//  Built once at init. Vertices stored as flat arrays
//  (x[], y[], z[]) for cache-friendly offset+project.
//  Eliminates ~2744 geometry rebuilds per frame.
// ======================================================

// --- Builder functions (run once at init, then discarded) ---

function _buildCubeVerts(size, cx, cy, cz) {
    const h = size / 2;
    return [
        {x:cx-h,y:cy-h,z:cz-h}, {x:cx+h,y:cy-h,z:cz-h}, {x:cx+h,y:cy+h,z:cz-h}, {x:cx-h,y:cy+h,z:cz-h},
        {x:cx-h,y:cy-h,z:cz+h}, {x:cx+h,y:cy-h,z:cz+h}, {x:cx+h,y:cy+h,z:cz+h}, {x:cx-h,y:cy+h,z:cz+h}
    ];
}

const CUBE_EDGES_IDX = [[0,1],[1,2],[2,3],[3,0],[4,5],[5,6],[6,7],[7,4],[0,4],[1,5],[2,6],[3,7]];

function _buildOuterTemplate(size, cubeIdx) {
    const h = size / 2;
    const fullVerts = _buildCubeVerts(size, 0, 0, 0);

    const ci = CUTOUT_VERTEX[cubeIdx];
    const cv = fullVerts[ci];

    const adjIndices = [];
    for (let i = 0; i < 8; i++) {
        if (i === ci) continue;
        const v = fullVerts[i];
        if (Math.abs(v.x-cv.x) + Math.abs(v.y-cv.y) + Math.abs(v.z-cv.z) === h * 2)
            adjIndices.push(i);
    }

    const vertices = [];
    const vertMap = {};
    for (let i = 0; i < 8; i++) {
        if (i !== ci) {
            vertMap[i] = vertices.length;
            vertices.push({...fullVerts[i]});
        }
    }

    const edgeVI = [];
    adjIndices.forEach(ai => {
        const av = fullVerts[ai];
        edgeVI.push(vertices.length);
        vertices.push({
            x: cv.x + (av.x - cv.x) * 0.25,
            y: cv.y + (av.y - cv.y) * 0.25,
            z: cv.z + (av.z - cv.z) * 0.25
        });
    });

    const v0 = fullVerts[adjIndices[0]], v1 = fullVerts[adjIndices[1]], v2 = fullVerts[adjIndices[2]];
    const cornerVI = [];
    cornerVI.push(vertices.length);
    vertices.push({x: cv.x+(v0.x-cv.x)*0.25+(v1.x-cv.x)*0.25, y: cv.y+(v0.y-cv.y)*0.25+(v1.y-cv.y)*0.25, z: cv.z+(v0.z-cv.z)*0.25+(v1.z-cv.z)*0.25});
    cornerVI.push(vertices.length);
    vertices.push({x: cv.x+(v0.x-cv.x)*0.25+(v2.x-cv.x)*0.25, y: cv.y+(v0.y-cv.y)*0.25+(v2.y-cv.y)*0.25, z: cv.z+(v0.z-cv.z)*0.25+(v2.z-cv.z)*0.25});
    cornerVI.push(vertices.length);
    vertices.push({x: cv.x+(v1.x-cv.x)*0.25+(v2.x-cv.x)*0.25, y: cv.y+(v1.y-cv.y)*0.25+(v2.y-cv.y)*0.25, z: cv.z+(v1.z-cv.z)*0.25+(v2.z-cv.z)*0.25});

    const ici = vertices.length;
    vertices.push({
        x: cv.x+(v0.x-cv.x)*0.25+(v1.x-cv.x)*0.25+(v2.x-cv.x)*0.25,
        y: cv.y+(v0.y-cv.y)*0.25+(v1.y-cv.y)*0.25+(v2.y-cv.y)*0.25,
        z: cv.z+(v0.z-cv.z)*0.25+(v1.z-cv.z)*0.25+(v2.z-cv.z)*0.25
    });

    const edges = [];
    CUBE_EDGES_IDX.forEach(([f,t]) => {
        if (f !== ci && t !== ci) {
            edges.push([vertMap[f], vertMap[t]]);
        } else {
            const nv = f === ci ? t : f;
            const ei = adjIndices.indexOf(nv);
            if (ei !== -1) edges.push([vertMap[nv], edgeVI[ei]]);
        }
    });
    edges.push([edgeVI[0],cornerVI[0]], [edgeVI[0],cornerVI[1]]);
    edges.push([edgeVI[1],cornerVI[0]], [edgeVI[1],cornerVI[2]]);
    edges.push([edgeVI[2],cornerVI[1]], [edgeVI[2],cornerVI[2]]);
    edges.push([cornerVI[0],ici], [cornerVI[1],ici], [cornerVI[2],ici]);

    // Flatten to typed arrays for cache-friendly access
    const n = vertices.length;
    const vx = new Float64Array(n);
    const vy = new Float64Array(n);
    const vz = new Float64Array(n);
    for (let i = 0; i < n; i++) {
        vx[i] = vertices[i].x;
        vy[i] = vertices[i].y;
        vz[i] = vertices[i].z;
    }
    return { vx, vy, vz, edges, vertCount: n };
}

function _buildSubTemplates(parentSize, cubeIdx) {
    const subSize = parentSize / 4;
    const h = subSize / 2;
    const mc = MISSING_CORNERS[cubeIdx];
    const result = [];

    for (let x = 0; x < 4; x++) {
        for (let y = 0; y < 4; y++) {
            for (let z = 0; z < 4; z++) {
                if (x === mc.x && y === mc.y && z === mc.z) continue;

                const cx = (x - 1.5) * subSize;
                const cy = (y - 1.5) * subSize;
                const cz = (z - 1.5) * subSize;

                // 8 vertices of a sub-cube, stored as flat arrays
                const vx = new Float64Array([cx-h, cx+h, cx+h, cx-h, cx-h, cx+h, cx+h, cx-h]);
                const vy = new Float64Array([cy-h, cy-h, cy+h, cy+h, cy-h, cy-h, cy+h, cy+h]);
                const vz = new Float64Array([cz-h, cz-h, cz-h, cz-h, cz+h, cz+h, cz+h, cz+h]);

                const dx = Math.abs(x - mc.x);
                const dy = Math.abs(y - mc.y);
                const dz = Math.abs(z - mc.z);

                result.push({
                    vx, vy, vz,
                    edges: CUBE_EDGES_IDX,
                    faces: CUBE_FACES,
                    isCutoutNeighbor: (dx + dy + dz === 1),
                    vertCount: 8
                });
            }
        }
    }
    return result;
}

// --- Pre-compute all 8 outer + subcube templates ---

const outerTemplates = new Array(8);  // [cubeIdx] → { vx, vy, vz, edges, vertCount }
const subTemplates   = new Array(8);  // [cubeIdx] → [ { vx, vy, vz, edges, faces, isCutoutNeighbor, vertCount }, ... ]

for (let idx = 0; idx < 8; idx++) {
    outerTemplates[idx] = _buildOuterTemplate(CUBE_SIZE, idx);
    subTemplates[idx]   = _buildSubTemplates(CUBE_SIZE, idx);
}

// Pre-compute the 8 cube position offsets (half-field-spacing)
const CUBE_OFFSETS = CUBE_POSITIONS.map(p => ({
    x: p[0] * FIELD_SPACING / 2,
    y: p[1] * FIELD_SPACING / 2,
    z: p[2] * FIELD_SPACING / 2
}));

// createCube still needed for edge indicator (not in hot path)
function createCube(size, cx, cy, cz) {
    const h = size / 2;
    return {
        vertices: [
            {x:cx-h,y:cy-h,z:cz-h}, {x:cx+h,y:cy-h,z:cz-h}, {x:cx+h,y:cy+h,z:cz-h}, {x:cx-h,y:cy+h,z:cz-h},
            {x:cx-h,y:cy-h,z:cz+h}, {x:cx+h,y:cy-h,z:cz+h}, {x:cx+h,y:cy+h,z:cz+h}, {x:cx-h,y:cy+h,z:cz+h}
        ],
        edges: CUBE_EDGES_IDX,
        faces: CUBE_FACES
    };
}


// === LEVELS : the recursive template, stated per level ===
const LEVELS = [
    { name: 'subcube',   size: SUB_SIZE,  count: 1, pitch: 0,                 omit: null,
      frame: null },
    { name: 'nodeGroup', size: CUBE_SIZE, count: 4, pitch: SUB_SIZE,          omit: ci => MISSING_CORNERS[ci],
      frame: ci => outerTemplates[ci], children: ci => subTemplates[ci] },
    { name: 'formation', size: FORMATION_SPACING, count: 2, pitch: FIELD_SPACING, omit: null,
      frame: null,  // only when selected [ as the edge indicator : createEdgeIndicator ] or in an inverted field mode [ reserved \ all-zero block, as the octal header's separators : src/amos7.encode_octal_header ]
      children: () => CUBE_OFFSETS }
];

// each element : its level, the lines and faces it adds at build time, at an offset
const ELEMENTS = {
    // one node group's frame : the outer cube with its corner cut
    nodeFrame(ci, co, push) {
const t = outerTemplates[ci];
const at = v => [t.vx[v] + co.x, t.vy[v] + co.y, t.vz[v] + co.z];
t.edges.forEach(([i, j]) => push(at(i), at(j)));
    },
    // the 63 sub-cubes of one node group : each its 8 points and centre
    nodeSubs(ci, co, each) {
subTemplates[ci].forEach(s => {
    const points = Array.from(s.vx, (_, v) => [s.vx[v] + co.x, s.vy[v] + co.y, s.vz[v] + co.z]);
    const center = [0, 1, 2].map(k => (points[0][k] + points[6][k]) / 2);
    each(points, center, s);
});
    },
    // the 8 node groups of a formation
    formation(each) {
CUBE_OFFSETS.forEach((co, ci) => each(ci, co));
    }
};

// === PROFILES : named settings per element type ===
// a profile overlays the page's motion groups [ ship, route, .. ] ; the url
// overrides stay on top. an empty profile is the page default.
// nesting : a profile may later name child profiles [ children: [ { element,
// profile } ] ] -- a formation of ships, a carrier with its shuttles. reserved.
// phases : a ship profile will hold sub-profiles per flight phase [ transit,
// approach, docking, rendezvous, slingshot, hyperspace entry \ exit ].
// level : the scale the element lives at [ LEVELS index ], a carrier flies
// the formation level's coarse corridors.
const PROFILES = {
    ship: {
        shuttle:   { level: 1 },
        scout:     { level: 1,
                     ship:  { accel: 220, topSpeed: 230, carrot: 60, damping: 0.5,
                              roll: 20, rollMax: 32, rollTime: 0.18,
                              trailStep: 5, trailPoints: 256, markerSize: 7 },
                     route: { turnRate: 200, turnAccel: 700 } },
        freighter: { level: 1,
                     ship:  { accel: 70, topSpeed: 95, carrot: 120, damping: 0.7,
                              roll: 6, rollMax: 10, rollTime: 0.45,
                              trailStep: 9, trailPoints: 900, courseAlpha: 0.45, markerSize: 15 },
                     route: { turnRate: 70, turnAccel: 180 } },
        carrier:   { level: 2,
                     ship:  { accel: 40, topSpeed: 70, carrot: 160, damping: 0.8,
                              roll: 3, rollMax: 6, rollTime: 0.7,
                              trailStep: 12, trailPoints: 1200, markerSize: 24, markerAlpha: 0.8 },
                     route: { turnRate: 40, turnAccel: 90 } }
    },
    formation: {}
};

// === FLIGHT PHASES : what a ship's character does in one moment ===
// multipliers on the profile's own values, blended along the flight :
// transit is the base, each other phase pulls towards its values by its
// weight [ 0 .. 1 ]. docking reproduces the braking the page always had
// [ pull 0.15 + 0.85 b, drag 1 + 8 [ 1 - b ], limit 0.04 + 0.96 b ].
// approach has its slot, no values yet [ today it only drives scale ].
const FLIGHT_PHASES = {
    transit:  { accelMul: 1,    dragMul: 1, speedMul: 1 },
    approach: {},
    docking:  { accelMul: 0.15, dragMul: 9, speedMul: 0.04 }
};
const PHASE_ORDER = ['approach', 'docking'];

// one profile with its inheritance resolved : parent first, own values on top.
// groups [ ship, route, phases.<name> ] merge key by key, a cycle stops the chain
function resolveProfile(type, name, seen = new Set()) {
    const own = PROFILES[type] && PROFILES[type][name];
    if (!own || seen.has(name)) return { phases: {} };
    seen.add(name);
    const base = own.inherits ? resolveProfile(type, own.inherits, seen) : { phases: {} };
    const result = { ...base, phases: { ...base.phases } };
    for (const key in own) {
        if (key === 'inherits') continue;
        if (key === 'phases') {
            for (const phase in own.phases)
                result.phases[phase] = { ...result.phases[phase], ...own.phases[phase] };
        } else if (own[key] && typeof own[key] === 'object') {
            result[key] = { ...base[key], ...own[key] };
        } else result[key] = own[key];
    }
    return result;
}

// the phase multipliers for this moment, into out [ no allocation per frame ]
// weights : { approach: w, docking: w } ; a profile's phases override the defaults
function blendFlightPhases(profile, weights, out) {
    const transit = FLIGHT_PHASES.transit;
    for (const key in transit) out[key] = (profile.phases.transit && profile.phases.transit[key]) ?? transit[key];
    for (const phase of PHASE_ORDER) {
        const w = weights[phase] || 0;
        if (w <= 0) continue;
        const own = profile.phases[phase] || {}, base = FLIGHT_PHASES[phase];
        for (const key in transit) {
            const v = own[key] ?? base[key];
            if (v !== undefined) out[key] += (v - out[key]) * w;
        }
    }
    return out;
}

// a flight : its resolved profile, and its members [ drones, shuttles, a
// formation ] -- each an offset or a nested flight. any ship is a group
// already : it can dispatch members, they leave and rejoin. members : shape only.
function resolveFlight(type, name) {
    return { profile: resolveProfile(type, name), members: [] };
}
