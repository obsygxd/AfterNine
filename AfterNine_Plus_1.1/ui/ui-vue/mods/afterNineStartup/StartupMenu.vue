<template>
  <Teleport to="body">
    <main
      v-if="visible"
      class="after-nine"
      :class="{ 'after-nine-live': phase === 'ready', 'an-clean': presentation!=='menu', 'an-photo': presentation==='photo' }"
      :style="{ '--an-key': accent }"
      aria-label="AfterNine"
    >
      <div v-if="phase !== 'ready'" class="after-nine-scene" aria-hidden="true"></div>
      <div v-else ref="cameraShade" class="after-nine-camera-shade" aria-hidden="true"></div>
      <header v-if="logoMode !== 'hidden'" class="after-nine-brand">
        <div v-if="logoMode.startsWith('beamng')" class="an-native-logo" :class="{ 'an-logo-white': logoMode === 'beamngWhite', 'an-logo-black': logoMode === 'beamngBlack' }">
          <img v-if="nativeLogoIndex < nativeLogoPaths.length" :src="nativeLogoPaths[nativeLogoIndex]"
            :key="nativeLogoPaths[nativeLogoIndex]" alt="BeamNG.drive" @error="nativeLogoIndex++" />
          <span v-else>BeamNG<i>.drive</i></span>
        </div>
        <h1 v-else-if="logoMode === 'afternine'">After<span>Nine</span><span class="after-nine-plus">+</span></h1>
      </header>

      <nav class="after-nine-actions" :class="{ 'after-nine-actions-hidden': garageOpen }" aria-label="Main menu" :inert="garageOpen || presentation!=='menu'">
        <button
          v-for="(item, index) in items"
          :key="item.title"
          :ref="node => { buttons[index] = node }"
          type="button"
          :class="{ 'after-nine-studio': item.garage }"
          :disabled="pending || (item.garage && phase !== 'ready')"
          @focus="select(index)"
          @click="activate(item)"
        >
          <span v-if="item.garage">After<span class="after-nine-studio-accent">Nine+</span> Studio</span>
          <span v-else>{{ item.title }}</span>
          <span aria-hidden="true">↗</span>
        </button>
      </nav>

      <div v-if="look.showStats && !garageOpen && presentation==='menu'" class="an-specs"><span v-for="stat in stats" :key="stat">{{ stat }}</span><span v-if="!stats.length">No configuration stats available</span></div>
      <footer class="after-nine-footer" :inert="presentation!=='menu'">
        <section v-if="phase === 'ready' && player.title" class="after-nine-player" tabindex="0" aria-label="Menu music player">
          <div class="after-nine-player-heading">
            <span class="after-nine-meter" :class="{ 'after-nine-meter-active': !player.paused }" aria-hidden="true">
              <i></i><i></i><i></i>
            </span>
            <Transition name="after-nine-song" mode="out-in">
              <MusicTrackTitle :key="player.title" :title="player.title" />
            </Transition>
            <div class="after-nine-player-controls">
              <button type="button" aria-label="Previous track" title="Previous track" :disabled="!player.canSkip" @click="skipMusic(-1)">⏮</button>
              <button type="button" class="after-nine-play-toggle" :aria-label="player.paused ? 'Play' : 'Pause'" :title="player.paused ? 'Play' : 'Pause'" @click="toggleMusic">
                <span aria-hidden="true" :class="player.paused ? 'after-nine-play-icon' : 'after-nine-pause-icon'"></span>
              </button>
              <button type="button" aria-label="Next track" title="Next track" :disabled="!player.canSkip" @click="skipMusic(1)">⏭</button>
              <button type="button" class="after-nine-repeat-toggle" aria-label="Repeat track"
                :aria-pressed="player.repeatTrack" :title="player.repeatTrack ? 'Repeat track on' : 'Repeat track off'" @click="toggleRepeatMusic">
                <span aria-hidden="true">↻<sup v-if="player.repeatTrack">1</sup></span>
              </button>
            </div>
          </div>
          <div v-if="player.web" class="after-nine-timeline">
            <span>{{ formatMusicTime(player.position) }}</span>
            <input type="range" min="0" :max="player.duration" step="0.05" :value="player.position" aria-label="Seek in track"
              :style="{ '--played': (player.position / player.duration * 100) + '%' }" @input="seekMusic(Number($event.target.value))" />
            <span>{{ formatMusicTime(player.duration) }}</span>
          </div>
          <div v-else-if="player.needsGesture" class="after-nine-timeline">
            <button type="button" class="after-nine-audio-unlock" @click="unlockMusicControls">Enable seek and 3D audio</button>
          </div>
        </section>
        <p v-if="pending || phase === 'loading' || phase === 'leaving'" class="after-nine-status" role="status">Loading…</p>
        <p v-else-if="phase === 'unavailable'" class="after-nine-status" role="status">3D scene unavailable</p>
        <p v-else-if="phase === 'ready' && vehicleLabel" class="after-nine-car">{{ vehicleLabel }}</p>
      </footer>

      <div v-if="garageOpen" class="garage-backdrop">
        <section class="garage-panel" role="dialog" aria-labelledby="garage-title"
          @focusin="onStudioFieldFocus" @focusout="onStudioFieldBlur" @pointerdown="onStudioFieldPointer" @click="onStudioFieldClick"
          @keydown="onStudioFieldKey" @keyup="onStudioFieldKey" @keypress="onStudioFieldKey">
          <header class="garage-heading">
            <h2 id="garage-title"><span class="garage-wordmark">After<span class="after-nine-studio-accent">Nine<span class="garage-wordmark-plus">+</span></span></span> Studio <small style="font-size:0.48em;font-weight:500;opacity:0.72;vertical-align:middle">v1.1</small></h2>
            <button ref="garageBack" type="button" class="garage-button" :disabled="garageSaving" @click="closeGarage">Back</button>
          </header>
          <form id="after-nine-garage-form" class="garage-form" @submit.prevent="saveGarage()">
            <nav class="garage-tabs" aria-label="Garage settings">
              <button
                v-for="tab in garageTabs"
                :key="tab"
                type="button"
                class="garage-button"
                :aria-pressed="garageTab === tab"
                @click="garageTab = tab"
              >{{ tab }}</button>
            </nav>
            <div :key="garageTab" class="garage-content" :class="{ 'garage-stage': garageTab === 'Camera' || garageTab === 'Showroom' }">
              <p v-if="!garageDraft && !garageMessage" class="garage-note" role="status">Loading garage settings…</p>
              <template v-if="garageDraft">
                <fieldset v-if="garageTab==='Extras'" class="an-extras" :disabled="garageBusy">
                  <legend>Personalization</legend>
                  <section class="garage-showroom-group">
                    <h3 id="an-brand-title">Main menu branding</h3>
                    <details class="an-brand-menu">
                      <summary aria-labelledby="an-brand-title an-brand-current">
                        <span id="an-brand-current">{{ brandingOptions[garageDraft.logoMode] }}</span>
                      </summary>
                      <button v-for="(label, mode) in brandingOptions" :key="mode" type="button"
                        :aria-pressed="garageDraft.logoMode === mode"
                        @click="garageDraft.logoMode = mode; $event.currentTarget.parentElement.open = false; $event.currentTarget.parentElement.querySelector('summary').focus()">{{ label }}</button>
                    </details>
                  </section>
                  <label>AfterNine plate <span class="garage-switch"><input :checked="garageDraft.customPlate !== false" @change="togglePlateMode($event.target.checked)" type="checkbox" role="switch" /><span class="garage-switch-track"></span></span></label>
                  <small v-if="garageDraft.customPlate === false" class="garage-note">Using the vehicle's original license plate.</small>
                  <div v-if="garageDraft.customPlate !== false" class="an-row an-plate-row">
                    <label class="an-plate-label">License plate
                      <input type="text" maxlength="10" placeholder="AFTERNINE+" :value="garageDraft.plate"
                        @input="editPlate" @keydown.enter.prevent.stop="saveCurrentPlate" />
                    </label>
                    <button type="button" class="garage-button" @click="saveCurrentPlate">Apply plate</button>
                  </div>
                  <label>Car stats <span class="garage-switch"><input :checked="garageDraft.showStats" @change="toggleCarStats($event.target.checked)" type="checkbox" role="switch" /><span class="garage-switch-track"></span></span></label>
                  <div v-if="garageDraft.showStats" class="an-stats-preview" role="status">
                    <span v-for="stat in stats" :key="stat">{{ stat }}</span>
                    <span v-if="!stats.length">No configuration stats available</span>
                  </div>
                  <small class="garage-note">Configuration figures are also shown on the main menu.</small>
                  <section class="an-accent-picker" aria-labelledby="an-accent-heading">
                    <h3 id="an-accent-heading">Accent color</h3>
                    <div class="an-colors" role="group" aria-label="Accent color presets">
                      <button v-for="color in swatches" :key="color" class="an-accent-swatch" type="button" :style="{backgroundColor:color}" :aria-label="color" :aria-pressed="color.toUpperCase()===garageDraft.accent.toUpperCase()" @click="chooseAccent(color)"></button>
                    </div>
                    <div class="garage-picker an-accent-wheel-picker">
                      <div class="garage-color-wheel an-accent-wheel" tabindex="0" role="group" aria-label="Accent color wheel. Left and right change hue, up and down change saturation."
                        @pointerdown="pickAccentWheel" @pointermove="moveAccentWheel" @keydown="stepAccentWheel">
                        <span class="garage-wheel-value" :style="{opacity: 1-accentWheel.v}"></span>
                        <span class="garage-wheel-cursor" :style="accentWheelMarker"></span>
                      </div>
                      <div class="garage-color-controls an-accent-controls">
                        <label class="garage-paint-hex">
                          <span class="garage-color-chip" :style="{backgroundColor:garageDraft.accent}"></span> HEX
                          <input type="text" aria-label="Custom accent HEX" :value="accentHexDraft" maxlength="7" placeholder="#FFD270"
                            @input="editAccentHex" @keydown.enter.prevent.stop="saveCurrentAccent" />
                        </label>
                        <label>Brightness <output>{{ Math.round(accentWheel.v*100) }}%</output>
                          <input type="range" min="0" max="100" step="1" :value="Math.round(accentWheel.v*100)" @input="setAccentBrightness($event.target.value)" />
                        </label>
                        <button type="button" class="garage-button an-apply-accent" @click="saveCurrentAccent">Apply color</button>
                      </div>
                    </div>
                  </section>
                </fieldset>
                <fieldset v-if="garageTab==='Extras'" class="an-extras" :disabled="garageBusy">
                  <legend>Presentation</legend>
                  <label>Cinematic Idle <span class="garage-switch"><input v-model="garageDraft.idle" type="checkbox" role="switch" /><span class="garage-switch-track"></span></span></label>
                  <label v-if="garageDraft.idle" class="garage-camera-control">Start after <input type="range" min="10" max="180" step="5" v-model.number="garageDraft.idleDelay" /><output>{{ garageDraft.idleDelay }} s</output></label>
                  <small class="garage-note">Idle hides the menu and keeps your camera and music settings. Move the mouse to return.</small>
                  <div class="an-row"><button type="button" class="garage-button" @click="startPhoto">Photo Mode</button>
                    <small class="garage-note">Press H in the menu to freeze the camera and hide the UI. Press H or Esc to return.</small>
                  </div>
                </fieldset>
                <fieldset v-if="garageTab==='Presets'" class="an-extras" :disabled="garageBusy">
                  <legend>Saved presets</legend>
                  <p class="garage-note">Save the displayed car, paint, playing track and applied Studio settings. Apply pending changes first.</p>
                  <div class="an-row">
                    <input class="an-name" type="text" placeholder="Preset name" aria-label="Preset name" v-model.trim="presetName" maxlength="28" @keydown.enter.prevent="profileAction(presetName,'save')" />
                    <button type="button" class="garage-button" :disabled="!presetName" @click="profileAction(presetName,'save')">Save current</button>
                  </div>
                  <div v-for="name in profiles" :key="name" class="an-row an-profile">
                    <strong>{{ name }}</strong>
                    <button v-for="action in ['load','replace','delete']" type="button" class="garage-button" :key="action" @click="profileAction(name,action)">{{ confirmProfile===action+':'+name?'Confirm':action }}</button>
                  </div>
                </fieldset>
                <fieldset v-if="garageTab === 'Vehicles'" :disabled="garageBusy">
                  <legend>{{ vehicleModel?.label || "All vehicles" }}</legend>
                  <div class="garage-choices" role="group" aria-label="Selection mode" @change="saveGarage(true)">
                    <label><input v-model="garageDraft.carMode" type="radio" name="an-car-mode" value="random" /> Random lineup</label>
                    <label><input v-model="garageDraft.carMode" type="radio" name="an-car-mode" value="fixed" /> Fixed car</label>
                  </div>
                  <div v-if="garageDraft.carMode === 'random'" class="garage-catalogue-tools">
                    <span class="garage-note">{{ garageDraft.pool.length ? garageDraft.pool.length + " in your lineup" : "Default lineup" }}</span>
                    <button v-if="garageDraft.pool.length" type="button" class="garage-button" @click="garageDraft.pool = []">Clear lineup</button>
                    <button type="button" class="garage-button garage-draw" @click="saveGarage(true, true)">Draw a car</button>
                  </div>
                  <div class="garage-catalogue-tools">
                    <button v-if="vehicleModel" type="button" class="garage-button" @click="showModels">All vehicles</button>
                    <input v-model.trim="vehicleSearch" class="garage-search" type="search" :aria-label="vehicleModel ? 'Search configurations' : 'Search vehicles'" :placeholder="vehicleModel ? 'Search configurations' : 'Search vehicles or brands'" />
                  </div>
                  <p v-if="vehicleLoading" class="garage-note" role="status">Loading configurations…</p>
                  <p v-else-if="!vehicleGroups.length" class="garage-note" role="status">No matching vehicles or configurations.</p>
                  <div class="garage-catalogue">
                    <section v-for="group in vehicleGroups" :key="group.label">
                      <h3 v-if="group.label">{{ group.label }}</h3>
                      <div class="garage-vehicle-grid">
                        <button
                          v-for="vehicle in group.entries"
                          :key="vehicle.id"
                          type="button"
                          class="garage-vehicle-card"
                          :aria-pressed="vehicleModel || group.direct ? (garageDraft.carMode === 'fixed' ? garageDraft.fixedCar === vehicle.id : garageDraft.pool.includes(vehicle.id)) : undefined"
                          @click="vehicleModel || group.direct ? pickConfiguration(vehicle) : showConfigurations(vehicle)"
                        >
                          <img v-if="vehicle.preview" :src="vehicle.preview" alt="" loading="lazy" @error="$event.currentTarget.hidden = true" />
                          <span>{{ vehicle.label }} <small v-if="vehicle.custom">Custom</small></span>
                        </button>
                      </div>
                    </section>
                  </div>
                  <p v-if="garageSwitching" class="garage-note" role="status">Switching car…</p>
                </fieldset>

                <fieldset v-if="garageTab === 'Showroom'" class="garage-showroom" aria-label="Showroom" :disabled="garageBusy">
                  <section class="garage-showroom-group" aria-labelledby="garage-location-title">
                    <h3 id="garage-location-title">Location</h3>
                    <div class="garage-choices">
                      <label v-for="location in garageLocations" :key="location.id">
                        <input v-model="garageDraft.location" type="radio" name="an-location" :value="location.id" />
                        {{ location.label }}
                      </label>
                    </div>
                    <p class="garage-note">A new location loads the next time BeamNG starts.</p>
                  </section>
                  <section v-if="garageLocations.some(loc => loc.id === garageDraft.location && loc.hasLighting)" class="garage-showroom-group" aria-labelledby="garage-lighting-title">
                    <h3 id="garage-lighting-title">Lighting</h3>
                    <div class="garage-choices">
                      <label><input v-model="garageDraft.lighting" type="radio" name="an-lighting" value="original" /> Original</label>
                      <label><input v-model="garageDraft.lighting" type="radio" name="an-lighting" value="workshop" /> Golden Hour</label>
                      <label><input v-model="garageDraft.lighting" type="radio" name="an-lighting" value="studio" /> Studio White</label>
                      <label><input v-model="garageDraft.lighting" type="radio" name="an-lighting" value="blueHour" /> Blue Hour</label>
                      <label><input v-model="garageDraft.lighting" type="radio" name="an-lighting" value="neon" /> Neon Split</label>
                      <label><input v-model="garageDraft.lighting" type="radio" name="an-lighting" value="tungsten" /> Tungsten</label>
                      <label><input v-model="garageDraft.lighting" type="radio" name="an-lighting" value="gallery" /> Gallery Warm</label>
                      <label><input v-model="garageDraft.lighting" type="radio" name="an-lighting" value="softbox" /> Softbox Neutral</label>
                    </div>
                  </section>
                  <section v-if="activeGarageLocation === 'legacyZoneB'" class="garage-showroom-group" aria-labelledby="garage-floor-title">
                    <h3 id="garage-floor-title">Floor</h3>
                    <div class="garage-tabs">
                      <button
                        v-for="(label, index) in zoneBBackgrounds"
                        :key="label"
                        type="button"
                        class="garage-button"
                        :aria-pressed="garageDraft.zoneBBackground === index + 1"
                        @click="switchZoneBBackground(index + 1)"
                      >{{ label }}</button>
                    </div>
                  </section>
                </fieldset>

                <fieldset v-if="garageTab === 'Camera'" class="garage-cameras" aria-label="Camera settings" :disabled="garageBusy">
                  <section class="garage-showroom-group" aria-label="Camera">
                    <div class="garage-tabs" role="group" aria-label="Camera categories">
                      <button v-for="group in cameraGroups" :key="group.id" type="button" class="garage-button"
                        :aria-pressed="cameraGroupId!=='director' && activeCameraGroup?.id === group.id" @click="stopPreview(); cameraGroupId = group.id">{{ group.label }}</button>
                      <button type="button" class="garage-button" :aria-pressed="cameraGroupId==='director'" @click="useDirector">Director</button>
                    </div>
                    <div v-if="cameraGroupId==='director' && point" class="an-director">
                      <div class="garage-tabs">
                        <button type="button" class="garage-button" v-for="(p,i) in garageDraft.director" :key="i" :aria-pressed="i===pointIndex" @click="pointIndex=i; previewDirector()">{{ i+1 }}</button>
                        <button type="button" class="garage-button" :disabled="garageDraft.director.length>=16" @click="changePoint('add')">+ Point</button>
                      </div>
                      <label v-for="field in editor" :key="field[0]" class="garage-camera-control">
                        <span>{{ field[1] }}</span><input type="range" :min="field[2]" :max="field[3]" v-model.number="point[field[0]]" @input="previewDirector()" />
                        <output>{{ point[field[0]] }}{{ field[4] }}</output>
                      </label>
                      <label class="garage-camera-control">Field of view<input type="range" min="18" max="60" v-model.number="garageDraft.directorLens" @input="previewDirector()" /><output>{{ garageDraft.directorLens }}°</output></label>
                      <div class="garage-tabs">
                        <button type="button" class="garage-button" :disabled="!pointIndex" @click="changePoint(-1)">Earlier</button>
                        <button type="button" class="garage-button" :disabled="pointIndex===garageDraft.director.length-1" @click="changePoint(1)">Later</button>
                        <button type="button" class="garage-button" :disabled="garageDraft.director.length<=2" @click="changePoint('remove')">Remove</button>
                        <button type="button" class="garage-button" @click="previewDirector(true)">Play loop</button>
                      </div>
                    </div>
                    <template v-else>
                    <label v-if="activeCameraGroup?.id === 'cuts'" class="garage-camera-control">
                      <span>Edit speed</span>
                      <input v-model.number="garageDraft.editSpeed" type="range" min="50" max="100" step="5" />
                      <output>{{ garageDraft.editSpeed }}%</output>
                    </label>
                    <div class="garage-camera-grid" role="radiogroup" aria-label="Camera presets">
                      <label v-for="camera in activeCameraGroup?.presets || []" :key="camera.id" class="garage-camera-option" :title="camera.description">
                        <input v-model="garageDraft.camera" type="radio" name="an-camera" :value="camera.id" />
                        <span><strong>{{ camera.label }}</strong><small>{{ camera.description }}</small></span>
                      </label>
                    </div>
                    </template>
                    <label class="garage-camera-control">
                      <span>Depth of Field</span><input type="range" min="0" max="100" step="5" v-model.number="garageDraft.depth" />
                      <output>{{ garageDraft.depth ? garageDraft.depth+'%' : 'Off' }}</output>
                    </label>
                    <label class="garage-camera-control">
                      <span>Beat Sync <small>Time Edits to the music</small></span>
                      <span class="garage-switch"><input v-model="garageDraft.beatSync" type="checkbox" role="switch" /><span class="garage-switch-track"></span></span>
                    </label>
                  </section>
                </fieldset>

                <fieldset v-if="garageTab === 'Paint' && currentPaint" class="garage-paint" aria-label="Body paint" :disabled="garageBusy">
                  <section class="garage-paint-section" aria-labelledby="garage-paint-layer">
                    <h3 id="garage-paint-layer">Paint layer</h3>
                    <div class="garage-tabs" role="group" aria-labelledby="garage-paint-layer">
                      <button
                        v-for="index in 3"
                        :key="index"
                        type="button"
                        class="garage-button"
                        :aria-pressed="paintLayer === index - 1"
                        @click="paintLayer = index - 1; syncWheel()"
                      >Paint {{ index }}</button>
                    </div>
                  </section>
                  <section class="garage-paint-section" aria-labelledby="garage-paint-factory">
                    <div class="garage-paint-row">
                      <h3 id="garage-paint-factory">Factory colors</h3>
                      <button type="button" class="garage-button garage-paint-default" :aria-pressed="defaultPaintActive" @click="resetPaint">Default paint</button>
                    </div>
                    <div v-if="factoryPalette.length" class="garage-paint-palette" role="group" aria-labelledby="garage-paint-factory">
                      <button
                        v-for="paint in factoryPalette"
                        :key="paint.id"
                        type="button"
                        class="garage-button garage-swatch"
                        :aria-pressed="!currentPaint.hex && currentPaint.factory === paint.id && currentPaint.factoryModel === currentModel"
                        :aria-label="paint.label"
                        :title="paint.label"
                        :style="{ '--paint': paint.hex }"
                        @click="selectFactoryPaint(paint)"
                      ></button>
                    </div>
                  </section>
                  <section class="garage-paint-section" aria-labelledby="garage-paint-custom">
                    <h3 id="garage-paint-custom">Custom color</h3>
                    <div class="garage-picker">
                      <div class="garage-color-wheel" tabindex="0" role="group" aria-label="Color wheel. Left and right change hue, up and down change saturation."
                        @pointerdown="pickWheel" @pointermove="moveWheel" @keydown="stepWheel">
                        <span class="garage-wheel-value" :style="{ opacity: .48 * (1 - wheel.v) }"></span>
                        <span class="garage-wheel-cursor" :style="wheelMarker"></span>
                      </div>
                      <div class="garage-color-controls">
                        <label class="garage-paint-hex">
                          <span class="garage-color-chip" :style="{ backgroundColor: wheelHex }"></span> HEX
                          <input v-model="hexDraft" type="text" maxlength="7" placeholder="#2F5278"
                            @input="enterHex($event.target)" @blur="hexDraft = wheelHex" @keydown.enter.prevent="$event.target.blur()" />
                        </label>
                        <label>Brightness <output>{{ Math.round(wheel.v * 100) }}%</output>
                          <input type="range" min="0" max="100" :value="Math.round(wheel.v * 100)" @input="setBrightness($event.target.value)" />
                        </label>
                        <small class="garage-note">Changes are saved automatically for this configuration.</small>
                      </div>
                    </div>
                  </section>
                  <section class="garage-paint-section" aria-labelledby="garage-paint-advanced">
                    <div class="garage-paint-row">
                      <h3 id="garage-paint-advanced">Advanced</h3>
                      <label class="garage-switch">
                        <input v-model="advancedOpen[paintLayer]" type="checkbox" role="switch" aria-labelledby="garage-paint-advanced" />
                        <span class="garage-switch-track" aria-hidden="true"></span>
                      </label>
                    </div>
                    <div v-if="advancedOpen[paintLayer]" class="garage-material">
                      <label v-for="field in materialFields" :key="field.key">
                        {{ field.label }} {{ currentPaint[field.key] }}%
                        <input :value="currentPaint[field.key]" type="range" min="0" max="100" @input="editMaterial(field.key, $event.target.value)" />
                      </label>
                    </div>
                  </section>
                </fieldset>

                <fieldset v-if="garageTab === 'Music'" class="garage-music" :disabled="garageBusy">
                  <legend>Menu music</legend>
                  <section class="garage-music-settings" aria-label="Sound settings" @change="saveMusic()">
                    <label class="garage-music-slider">
                      <span>Volume</span>
                      <input v-model.number="garageDraft.volume" type="range" min="0" max="100" />
                      <output>{{ garageDraft.volume }}%</output>
                    </label>
                    <label v-if="garageReverbKey" class="garage-music-slider">
                      <span>Reverb</span>
                      <input v-model.number="garageDraft[garageReverbKey]" type="range" min="0" max="100" />
                      <output>{{ garageDraft[garageReverbKey] }}%</output>
                    </label>
                    <div class="garage-music-switches">
                      <label>
                        3D audio
                        <span class="garage-switch">
                          <input v-model="garageDraft.spatialMusic" type="checkbox" role="switch" />
                          <span class="garage-switch-track" aria-hidden="true"></span>
                        </span>
                      </label>
                      <label>
                        Garage ambience
                        <span class="garage-switch">
                          <input v-model="garageDraft.ambience" type="checkbox" role="switch" />
                          <span class="garage-switch-track" aria-hidden="true"></span>
                        </span>
                      </label>
                    </div>
                  </section>

                  <div class="garage-music-library-heading">
                    <h3>Tracks</h3>
                    <span v-if="player.queue.length" class="garage-note">{{ player.queue.length }} up next</span>
                  </div>
                  <ul class="garage-music-library" aria-label="Menu music tracks">
                    <li>
                      <label><input :checked="garageDraft.track === '@off'" type="radio" name="an-track" value="@off" @click="saveMusic('@off')" /> <span>Off</span></label>
                    </li>
                    <li v-for="track in availableMusicTracks" :key="track">
                      <label>
                        <input :checked="garageDraft.track === track" type="radio" name="an-track" :value="track" @click="saveMusic(track)" />
                        <span class="after-nine-track" :title="musicLabel(track)">{{ musicLabel(track) }}</span>
                      </label>
                      <button type="button" class="garage-button garage-queue-button"
                        :aria-pressed="queuedTracks.has(track)" :disabled="!player.title"
                        :aria-label="(queuedTracks.has(track) ? 'Remove from queue: ' : 'Play next: ') + musicLabel(track)"
                        :title="queuedTracks.has(track) ? 'Remove from queue' : 'Add to queue'" @click="toggleQueuedMusic(track)">
                        <span aria-hidden="true">{{ queuedTracks.has(track) ? '−' : '+' }}</span>
                      </button>
                      <span v-if="queuedTracks.has(track)" class="garage-queue-position" :title="'Queue position ' + queuedTracks.get(track)">{{ queuedTracks.get(track) }}</span>
                    </li>
                  </ul>
                  <details class="garage-music-help">
                    <summary>Add your own music</summary>
                    <p class="garage-note">Add MP3, OGG or WAV files to <code>settings/afterNineGaragePack/music</code>.</p>
                  </details>
                </fieldset>

              </template>
            </div>
          </form>
          <footer class="garage-footer">
            <p class="garage-message" role="status">{{ garageMessage }}</p>
            <button v-if="garageTab !== 'Music' && garageTab !== 'Paint' && garageTab !== 'Presets'" type="submit" form="after-nine-garage-form" class="garage-button garage-save" :disabled="!garageDraft || garageBusy">{{ garageSaving ? "Saving…" : "Apply settings" }}</button>
          </footer>
        </section>
      </div>
    </main>
  </Teleport>
</template>

<script>
const modInfo = {
  uiSlots: ["mainmenu.top"],
}

</script>

<script setup>
import { computed, nextTick, onBeforeUnmount, onMounted, ref, watch } from "vue"
import { useRoute } from "vue-router"
import { lua, useBridge } from "@/bridge"
import { runRaw, serialize } from "@/bridge/libs/Lua.js"
import { SysInfo } from "@/services"
import { setBeatAnalysis, player, seekMusic, skipMusic, toggleMusic, toggleRepeatMusic, toggleQueuedMusic, unlockMusicControls } from "./musicPlayer.js"
import MusicTrackTitle from "./MusicTrackTitle.vue"

const studioName = "AfterNine+ Studio"
const items = [
  { title: "Freeroam", route: "menu.freeroamLevels" },
  { title: "Split-Screen", route: "menu.discover.multiseat" },
  { title: "Career", route: "career.profiles" },
  { title: "Mods", route: "menu.mods.local" },
  { title: "Settings", route: "options" },
  { title: "More", route: "menu.others" },
  { title: studioName, garage: true },
  { title: "Quit" },
]
const materialFields = [
  { key: "chrominess", label: "Chrominess", default: 50 },
  { key: "metallic", label: "Metallic", default: 20 },
  { key: "roughness", label: "Roughness", default: 50 },
  { key: "clearcoat", label: "Clear Coat", default: 80 },
  { key: "clearcoatRoughness", label: "Clear Coat Roughness", default: 0 },
]
const garageTabs = ["Vehicles", "Paint", "Showroom", "Camera", "Music", "Extras", "Presets"]
function factoryPaint() {
  const paint = { hex: "", customMaterial: false, factory: "", factoryModel: "" }
  for (const field of materialFields) paint[field.key] = field.default
  return paint
}
const { events } = useBridge()
const route = useRoute()
const phase = ref("idle")
const selected = ref(-1)
const vehicleLabel = ref("")
const pending = ref(false)
const garageOpen = ref(false)
const garageBack = ref(null)
const garageDraft = ref(null)
const garageTab = ref("Vehicles")
const paintLayer = ref(0)
const advancedOpen = ref([false, false, false])
const currentPaint = computed(() => garageDraft.value?.paints?.[paintLayer.value])
const defaultPaintActive = computed(() => {
  const paint = currentPaint.value
  return !!paint && !paint.hex && !paint.factory && !paint.customMaterial
})
const garageCatalogue = ref([])
const garageRecent = ref([])
const factoryPalette = ref([])
const currentModel = ref("")
const vehicleModel = ref(null)
const vehicleConfigs = ref([])
const vehicleSearch = ref("")
const vehicleLoading = ref(false)
const garageTracks = ref([])
const availableMusicTracks = computed(() => ["", ...garageTracks.value])
const queuedTracks = computed(() => new Map(player.queue.map((track, index) => [track, index + 1])))

function bridgeArray(value) {
  if (Array.isArray(value)) return value
  if (!value || typeof value !== "object") return []
  return Object.keys(value).filter(key => /^[1-9]\d*$/.test(key))
    .sort((a, b) => Number(a) - Number(b)).map(key => value[key])
}
function trackArray(value) {
  return bridgeArray(value).filter(track => typeof track === "string")
}

function musicLabel(track) {
  return track === "" ? "Kistol - Forget Me Not" : track.replace(/\.[^.]+$/, "")
}

function formatMusicTime(seconds) {
  const total = Math.floor(seconds)
  return Math.floor(total / 60) + ":" + String(total % 60).padStart(2, "0")
}

const garageLocations = ref([])
const cameraGroups = ref([])
const cameraShade = ref(null)
let shotTransition

// The veil sits behind the UI. A single event per transition avoids driving
// the browser from the render loop. The animation always clears itself.
function onCameraDip(seconds) {
  const layer = cameraShade.value
  if (!layer?.animate || !visible.value || phase.value !== "ready") return
  const ms = Math.min(700, Math.max(75, Number(seconds) * 1000 || 180))
  const start = shotTransition ? Number(getComputedStyle(layer).opacity) : 0
  shotTransition?.cancel()
  const animation = layer.animate([
    { opacity: start, offset: 0, easing: "ease-in-out" },
    { opacity: 1, offset: .35 },
    { opacity: 1, offset: .52, easing: "ease-in-out" },
    { opacity: 0, offset: 1 },
  ], { duration: ms * 2.3 })
  shotTransition = animation
  animation.onfinish = () => { if (shotTransition === animation) shotTransition = null }
}

const cameraGroupId = ref("")
const activeCameraGroup = computed(() => cameraGroups.value.find(group => group.id === cameraGroupId.value)
  || cameraGroups.value.find(group => group.presets.some(camera => camera.id === garageDraft.value?.camera))
  || cameraGroups.value[0])
const activeGarageLocation = ref("")
const garageReverbKey = ref("")
const zoneBBackgrounds = ref([])
const garageMessage = ref("")
const garageSaving = ref(false)
const garageSwitching = ref(false)
const garageBusy = computed(() => garageSaving.value || garageSwitching.value)
const buttons = []
let openTimer
let garageSwitchTimer
let alive = true
let lastStatusEvent = 0
let lastCarEvent = 0
let catalogueRequest = 0

const vehicleGroups = computed(() => {
  const search = vehicleSearch.value.toLowerCase()
  const entries = (vehicleModel.value ? vehicleConfigs.value : garageCatalogue.value)
    .filter(item => `${item.label} ${item.brand || ""}`.toLowerCase().includes(search))
  if (vehicleModel.value) return entries.length ? [{ label: "", entries }] : []
  const grouped = new Map()
  for (const entry of entries) {
    if (!grouped.has(entry.brand)) grouped.set(entry.brand, [])
    grouped.get(entry.brand).push(entry)
  }
  const groups = [...grouped].sort(([a], [b]) => a.localeCompare(b)).map(([label, entries]) => ({ label, entries }))
  const recent = garageRecent.value.filter(item => item.label.toLowerCase().includes(search))
  if (recent.length) groups.unshift({ label: "Recent", entries: recent, direct: true })
  return groups
})

function showModels() {
  catalogueRequest += 1
  vehicleModel.value = null
  vehicleSearch.value = ""
  vehicleConfigs.value = []
  vehicleLoading.value = false
}

async function showConfigurations(vehicle) {
  const request = ++catalogueRequest
  vehicleModel.value = vehicle
  vehicleSearch.value = ""
  vehicleConfigs.value = []
  vehicleLoading.value = true
  try {
    const args = [vehicle.model, vehicle.sub, vehicle.brand].map(serialize).join(", ")
    const configurations = await command(`getGarageVehicleConfigs(${args})`)
    if (request === catalogueRequest) vehicleConfigs.value = Array.isArray(configurations) ? configurations : []
  } catch {
    if (request === catalogueRequest) garageMessage.value = "Configurations could not be loaded."
  } finally {
    if (request === catalogueRequest) vehicleLoading.value = false
  }
}

function pickConfiguration(vehicle) {
  if (garageBusy.value) return
  const draft = garageDraft.value
  if (draft.carMode === "fixed") {
    draft.fixedCar = vehicle.id
    saveGarage(true)
  } else {
    draft.pool = draft.pool.includes(vehicle.id) ? draft.pool.filter(id => id !== vehicle.id) : [...draft.pool, vehicle.id]
  }
}

function selectFactoryPaint(paint) {
  garageDraft.value.paints[paintLayer.value] = {
    ...factoryPaint(), factory: paint.id, factoryModel: currentModel.value,
    customMaterial: currentPaint.value.customMaterial,
  }
  for (const field of materialFields) currentPaint.value[field.key] = paint[field.key]
  syncWheel()
  queuePaint()
}

const wheel = ref({ h: 0, s: 0, v: 1 })
const hexDraft = ref("#FFFFFF")
const defaultColors = ref([])
const wheelMarker = computed(() => {
  const { h, s } = wheel.value
  const a = h * Math.PI / 180
  return { left: (50 + 50 * s * Math.sin(a)) + "%", top: (50 - 50 * s * Math.cos(a)) + "%" }
})
const wheelHex = computed(() => {
  const { h, s, v } = wheel.value
  const channel = n => {
    const k = (n + h / 60) % 6
    const c = v * (1 - s * Math.max(0, Math.min(k, 4 - k, 1)))
    return Math.round(c * 255).toString(16).padStart(2, "0")
  }
  return ("#" + channel(5) + channel(3) + channel(1)).toUpperCase()
})

function syncWheel() {
  const slot = currentPaint.value
  if (!slot) return
  const hex = slot.hex || factoryPalette.value.find(p => p.id === slot.factory)?.hex || defaultColors.value[paintLayer.value] || "#FFFFFF"
  const [r, g, b] = [1,3,5].map(i => parseInt(hex.slice(i,i+2),16) / 255)
  const v = Math.max(r,g,b)
  const delta = v - Math.min(r,g,b)
  let h = wheel.value.h
  if (delta) {
    const sector = v === r ? (g-b)/delta : v === g ? (b-r)/delta + 2 : (r-g)/delta + 4
    h = (sector * 60 + 360) % 360
  }
  wheel.value = { h, s: v ? delta/v : 0, v }
  hexDraft.value = wheelHex.value
}
function resetPaint() {
  garageDraft.value.paints[paintLayer.value] = factoryPaint()
  syncWheel()
  queuePaint()
}
function applyWheel() {
  currentPaint.value.hex = wheelHex.value
  hexDraft.value = wheelHex.value
  queuePaint()
}
function pickWheel(event) {
  if (event.button !== 0 || event.isPrimary === false) return
  event.currentTarget.setPointerCapture(event.pointerId)
  if (!wheel.value.v) wheel.value.v = .8
  moveWheel(event)
}
function moveWheel(event) {
  if (!event.currentTarget.hasPointerCapture(event.pointerId)) return
  const rect = event.currentTarget.getBoundingClientRect()
  const x = (event.clientX - rect.left) / rect.width * 2 - 1
  const y = (event.clientY - rect.top) / rect.height * 2 - 1
  if (x || y) wheel.value.h = (Math.atan2(x,-y) * 180/Math.PI + 360) % 360
  wheel.value.s = Math.min(1, Math.hypot(x,y))
  applyWheel()
}
function stepWheel(event) {
  const { key } = event
  if (!["ArrowLeft","ArrowRight","ArrowUp","ArrowDown"].includes(key)) return
  event.preventDefault()
  event.stopPropagation()
  const p = wheel.value
  if (key === "ArrowLeft" || key === "ArrowRight") p.h = (p.h + (key === "ArrowRight" ? 5 : -5) + 360) % 360
  else p.s = Math.max(0, Math.min(1, p.s + (key === "ArrowUp" ? .02 : -.02)))
  applyWheel()
}
function setBrightness(value) {
  wheel.value.v = Number(value) / 100
  applyWheel()
}
function enterHex(input) {
  const value = input.value.trim().replace(/^#/, "")
  if (!/^[a-f0-9]{6}$/i.test(value)) return
  currentPaint.value.hex = "#" + value.toUpperCase()
  syncWheel()
  queuePaint()
}

let paintTimer
let paintInFlight = Promise.resolve(true)
let paintRevision = 0
function onPaintSaveFailed() {
  garageMessage.value = "Paint could not be saved."
}
function editMaterial(key, value) {
  const paint = currentPaint.value
  const amount = Number(value)
  if (!paint || Number(paint[key]) === amount) return
  paint[key] = amount
  paint.customMaterial = true
  queuePaint()
}

function queuePaint() {
  if (garageTab.value !== "Paint" || !garageOpen.value || garageBusy.value) return
  if (paintTimer == null) paintTimer = setTimeout(sendPaint, 32)
}
function sendPaint() {
  if (paintTimer == null) return paintInFlight
  clearTimeout(paintTimer)
  paintTimer = null
  const draft = garageDraft.value
  if (!draft?.paintVehicleId || garageSwitching.value) return paintInFlight
  const revision = ++paintRevision
  const request = `updatePaint(${serialize(draft.paintVehicleId)}, ${serialize(draft.paints)})`
  garageMessage.value = ""
  paintInFlight = paintInFlight.catch(() => false).then(() => command(request)).then(ok => {
    if (revision === paintRevision && !ok && draft === garageDraft.value) onPaintSaveFailed()
    return ok === true
  }).catch(() => { if (revision === paintRevision) onPaintSaveFailed(); return false })
  return paintInFlight
}

const visible = computed(() => route.name === "menu" &&
  (!SysInfo.gameState.value || ["loading", "ready", "leaving"].includes(phase.value)))

const look = ref({accent:"#ffd270",idle:true,idleDelay:30,logoMode:"afternine"})
const brandingOptions = {
  afternine: "AfterNine+",
  beamng: "BeamNG.drive Original",
  beamngLight: "BeamNG.drive White & Orange",
  beamngWhite: "Monochrome White",
  beamngBlack: "Monochrome Black",
  hidden: "Hidden"
}
const nativeLogoPaths = computed(() => [logoMode.value === "beamngLight"
  ? "/ui/ui-vue/mods/afterNineStartup/beamng-light.png"
  : "/ui/ui-vue/mods/afterNineStartup/beamng-wordmark.png"])
const nativeLogoIndex = ref(0)
const logoMode = computed(()=>garageOpen.value && garageDraft.value?.logoMode || look.value.logoMode || "afternine")
watch(logoMode, () => { nativeLogoIndex.value = 0 })
const presentation = ref("menu")
const profiles = ref([])
const presetName = ref("")
const pointIndex = ref(0)
const point = computed(() => garageDraft.value?.director?.[pointIndex.value])
const editor = [
  ["angle", "Angle", -180, 180, "°"], ["distance", "Distance", 50, 260, "%"],
  ["height", "Height", 20, 500, " cm"], ["aim", "Aim height", 10, 95, "%"], ["seconds", "To next point", 2, 20, " s"]
]
const stats = computed(() => {
  const d=look.value.specs || {}
  return [["Power"," hp"],["Torque"," Nm"],["Weight"," kg"],["Drivetrain",""],["Transmission",""]]
    .filter(([k])=>d[k] !== undefined && d[k] !== null && d[k] !== "").map(([k,unit])=>String(d[k])+unit)
})
const accent = computed(() => garageOpen.value && garageDraft.value?.accent || look.value.accent || "#ffd270")
const swatches=["#ffd270","#ff9261","#ff7991","#d2a0ff","#84baff","#54e2df","#91e597","#eeeeee"]
const accentHexDraft=ref("#FFD270")
const accentWheel=ref({h:40,s:.56,v:1})
const accentWheelMarker=computed(()=>{
  const {h,s}=accentWheel.value
  const a=h*Math.PI/180
  return {left:(50+50*s*Math.sin(a))+"%",top:(50-50*s*Math.cos(a))+"%"}
})
const live = computed(() => visible.value && phase.value==="ready" && !pending.value && !garageOpen.value && !garageSwitching.value)
let idleTimer, pointTimer, previewing=false, appearanceRequest=0
function acceptPresentation(data) {
  if (!alive || !data || typeof data!=="object") return false
  ++appearanceRequest
  look.value={...look.value,...data}
  return true
}
function onPresentationChanged(data) {
  acceptPresentation(data)
}
async function refreshLook() {
  const id=++appearanceRequest
  try {
    const data=await command("getPresentation()")
    if (alive && id===appearanceRequest && data && typeof data==="object") acceptPresentation(data)
  } catch {}
}
function scheduleIdle() {
  clearTimeout(idleTimer)
  if (live.value && look.value.idle && presentation.value==="menu") {
    idleTimer=setTimeout(()=>{
      if (live.value && presentation.value==="menu" && !document.hidden) present("idle")
    }, (look.value.idleDelay || 30)*1000)
  }
}
function present(mode) {
  presentation.value=mode
  document.documentElement.classList.toggle("an-clean",mode!=="menu")
  if (mode==="photo") { shotTransition?.cancel(); shotTransition=null }
  if (mode!=="menu") document.activeElement?.blur?.()
  void command("setPresentation("+serialize(mode)+")").then(ok=>{
    if (mode!=="menu" && !ok && presentation.value===mode) present("menu")
  }).catch(()=>{ if (mode!=="menu" && presentation.value===mode) present("menu") })
  scheduleIdle()
}
function startPhoto() {
  closeGarage()
  present("photo")
}
function wakeIdle() {
  if (alive && presentation.value==="idle") present("menu")
}
// The engine's dedicated Menu action and CEF can both deliver H.
let lastPhotoPress=null
function resetPhotoKeys() {
  lastPhotoPress=null
}
function photoKey(key, source) {
  if (!alive || !live.value || (key!=="h" && key!=="escape")) return
  const active=document.activeElement
  if (active?.isContentEditable || active?.matches?.("input,textarea,select")) return
  if (key==="escape" && presentation.value!=="photo") return
  const now=performance.now()
  if (lastPhotoPress?.key===key && lastPhotoPress.source!==source && now-lastPhotoPress.time<250) return
  lastPhotoPress={key,source,time:now}
  present(presentation.value==="photo" ? "menu" : "photo")
}
function enginePhotoShortcut(key) {
  if (key==="h") photoKey("h","engine")
}
function activity(e) {
  const movement=e.type==="pointermove" || e.type==="mousemove"
  if (e.type==="ui_nav" && !e.detail?.value) return
  if (e.type==="keydown" && live.value) {
    const h=e.code==="KeyH" || e.key?.toLowerCase()==="h" || e.keyCode===72
    const esc=e.code==="Escape" || e.key==="Escape" || e.keyCode===27
    if ((h || (esc && presentation.value==="photo")) && !e.ctrlKey && !e.altKey && !e.metaKey && !e.isComposing) {
      e.preventDefault()
      e.stopImmediatePropagation()
      if (!e.repeat) photoKey(h?"h":"escape","cef")
      return
    }
  }
  if (presentation.value!=="menu") {
    if (presentation.value==="photo") {
      // Ignore unrelated navigation or mouse movement generated by a key press.
      if (e.type==="ui_nav" && (!["menu","back"].includes(e.detail?.name) || performance.now()-(lastPhotoPress?.time ?? -1000)<250)) return
      if (movement || e.type==="keydown" || e.type==="wheel") return
    }
    if (e.type==="keydown" && e.repeat) return
    if (!movement) { e.preventDefault(); e.stopImmediatePropagation() }
    present("menu")
    return
  }
  if (!live.value) return
  scheduleIdle()
}
const activityEvents=["pointermove","mousemove","pointerdown","mousedown","wheel","keydown","ui_nav"]
watch([live,look],()=>{
  if (!live.value && presentation.value!=="menu") present("menu")
  scheduleIdle()
})
watch([live,presentation,look],()=>{
  setBeatAnalysis(phase.value==="ready" && visible.value && presentation.value!=="photo" &&
    !!look.value.beatSync)
})
watch(phase,state=>{ if(state==="ready") void refreshLook() })
watch(vehicleLabel,()=>{ if (phase.value==="ready") void refreshLook() })

function useDirector() {
  const draft=garageDraft.value
  cameraGroupId.value="director"
  draft.camera="director"
  if (!draft.director.length) {
    draft.director=[{angle:35,distance:157,height:95,aim:48,seconds:7},
      {angle:112,distance:140,height:135,aim:50,seconds:7},
      {angle:-102,distance:162,height:85,aim:45,seconds:9}]
  }
  pointIndex.value=0
  previewDirector()
}
function stopPreview() {
  clearTimeout(pointTimer)
  if (previewing) void command('setPresentation("menu")')
  previewing=false
}
function previewDirector(loop=false) {
  clearTimeout(pointTimer)
  const d=garageDraft.value
  if (!point.value || !d) return
  previewing=true
  d.camera="director"
  pointTimer=setTimeout(async()=>{
    const list=loop?d.director:[point.value]
    const ok=await command("previewDirector("+serialize(list)+","+Number(d.directorLens)+")").catch(()=>false)
    if (previewing) garageMessage.value=ok?(loop?"Playing preview. Apply settings to save this path.":"Point preview. Apply settings to save this path."):"Too close to the car or a wall. Adjust distance or height."
  },65)
}
function changePoint(action) {
  const list=garageDraft.value.director
  let i=pointIndex.value
  if (action==="add") {
    const p={...list[i],angle:((list[i].angle+225)%360)-180}
    list.splice(++i,0,p)
  } else if (action==="remove") {
    list.splice(i,1)
    i=Math.min(i,list.length-1)
  } else {
    const j=i+action
    list.splice(j,0,list.splice(i,1)[0])
    i=j
  }
  pointIndex.value=i
  previewDirector()
}
async function listProfiles() {
  try {
    const list=await command("listProfiles()")
    if (list==null || list===false) throw new Error("Cannot read presets")
    profiles.value=trackArray(list)
  } catch {
    profiles.value=[]
    garageMessage.value="Saved presets could not be read."
  }
}
const confirmProfile = ref("")
async function profileAction(name,action) {
  if (!name || garageBusy.value) return
  if (action==="delete" || action==="replace") {
    const token=action+":"+name
    if (confirmProfile.value!==token) {
      confirmProfile.value=token
      garageMessage.value="Click again to "+action+" this preset."
      return
    }
  }
  confirmProfile.value=""
  garageSaving.value=true
  try {
    await sendPaint()
    if (action==="load") {
      const result=await command("loadProfile("+serialize(name)+")")
      if (!result?.saved) { garageMessage.value="Cannot load preset. Check the installed vehicle and camera path."; return }
      await openGarage()
      await refreshLook()
      garageMessage.value=result.locationPending ? "Preset loaded. Restart BeamNG to change the showroom." :
        !result.live ? "Preset saved, but some settings could not be applied. Restart BeamNG." :
        result.switching && garageSwitching.value ? "Loading preset vehicle…" : "Preset loaded."
    } else {
      const ok=await command("storeProfile("+serialize(name)+","+serialize(action)+")")
      if (ok) { presetName.value=""; await listProfiles() }
      garageMessage.value=ok?(action==="delete"?"Preset deleted.":"Preset saved."):"Name already used or preset could not be saved."
    }
  } catch { garageMessage.value="Preset operation failed." }
  finally { garageSaving.value=false }
}

// Accent HSV is deliberately independent of the vehicle Paint wheel.
function accentHsvToHex({h,s,v}) {
  const channel=n=>{
    const k=(n+h/60)%6
    const c=v*(1-s*Math.max(0,Math.min(k,4-k,1)))
    return Math.round(c*255).toString(16).padStart(2,"0")
  }
  return ("#"+channel(5)+channel(3)+channel(1)).toUpperCase()
}
function syncAccentWheel(color) {
  const hex=normalizedAccent(color)
  if (!hex) return
  const [r,g,b]=[1,3,5].map(i=>parseInt(hex.slice(i,i+2),16)/255)
  const v=Math.max(r,g,b)
  const delta=v-Math.min(r,g,b)
  let h=accentWheel.value.h
  if (delta) {
    const sector=v===r ? (g-b)/delta : v===g ? (b-r)/delta+2 : (r-g)/delta+4
    h=(sector*60+360)%360
  }
  accentWheel.value={h,s:v ? delta/v : 0,v}
}
function applyAccentWheel() {
  if (!garageDraft.value || garageBusy.value) return
  const hex=accentHsvToHex(accentWheel.value)
  accentHexDraft.value=hex
  garageDraft.value.accent=hex
}
function pickAccentWheel(event) {
  if (event.button!==0 || event.isPrimary===false || garageBusy.value) return
  event.currentTarget.focus({preventScroll:true})
  event.currentTarget.setPointerCapture(event.pointerId)
  if (accentWheel.value.v===0) accentWheel.value.v=1
  moveAccentWheel(event)
}
function moveAccentWheel(event) {
  if (garageBusy.value || !event.currentTarget.hasPointerCapture(event.pointerId)) return
  const rect=event.currentTarget.getBoundingClientRect()
  if (rect.width<=0 || rect.height<=0) return
  const x=(event.clientX-rect.left)/rect.width*2-1
  const y=(event.clientY-rect.top)/rect.height*2-1
  if (x || y) accentWheel.value.h=(Math.atan2(x,-y)*180/Math.PI+360)%360
  accentWheel.value.s=Math.min(1,Math.hypot(x,y))
  applyAccentWheel()
}
function stepAccentWheel(event) {
  const {key}=event
  if (garageBusy.value || !["ArrowLeft","ArrowRight","ArrowUp","ArrowDown"].includes(key)) return
  event.preventDefault()
  event.stopPropagation()
  const p=accentWheel.value
  if (key==="ArrowLeft" || key==="ArrowRight") p.h=(p.h+(key==="ArrowRight"?5:-5)+360)%360
  else p.s=Math.max(0,Math.min(1,p.s+(key==="ArrowUp"?.02:-.02)))
  applyAccentWheel()
}
function setAccentBrightness(value) {
  if (garageBusy.value) return
  const v=Number(value)
  if (!Number.isFinite(v)) return
  accentWheel.value.v=Math.max(0,Math.min(1,v/100))
  applyAccentWheel()
}
function normalizedAccent(value) {
  const hex=String(value || "").trim().replace(/^#/,"").toUpperCase()
  return /^[0-9A-F]{6}$/.test(hex) ? "#"+hex : null
}
function editAccentHex(event) {
  // Keep the editable text separate from the active accent. A change to
  // a swatch, preview or another reactive value must not erase a partial HEX.
  const text=event.target.value.toUpperCase().replace(/[^#0-9A-F]/g,"").replace(/(?!^)#/g,"").slice(0,7)
  event.target.value=text
  accentHexDraft.value=text
  const hex=normalizedAccent(text)
  if (hex && garageDraft.value) {
    garageDraft.value.accent=hex
    syncAccentWheel(hex)
  }
}
function chooseAccent(color) {
  const hex=normalizedAccent(color)
  if (!hex || !garageDraft.value) return
  accentHexDraft.value=hex
  garageDraft.value.accent=hex
  syncAccentWheel(hex)
}
async function saveCurrentAccent() {
  const draft=garageDraft.value
  if (!draft || garageBusy.value) return
  const hex=normalizedAccent(accentHexDraft.value)
  if (!hex) {
    garageMessage.value="Enter a six-digit HEX color, for example #84BAFF."
    return
  }
  draft.accent=hex
  accentHexDraft.value=hex
  garageSaving.value=true
  garageMessage.value=""
  try {
    const data=await command(`saveAccentColor(${serialize(hex)})`)
    if (!data || String(data.accent).toUpperCase()!==hex) throw new Error("Accent not saved")
    acceptPresentation(data)
    garageMessage.value="Accent color saved."
  } catch {
    garageMessage.value="Accent color could not be saved."
  } finally { garageSaving.value=false }
}

function command(call) {
  return runRaw(`extensions.afterNineStartup and extensions.afterNineStartup.${call}`)
}

// Text fields in a Teleport do not always acquire BeamNG's CEF typing
// mode automatically. Explicitly request it on pointer/focus/click and
// relinquish it on blur, tab changes, panel closure and unmount.
let studioTextField=null
let studioTypingRequested=false
function isStudioTextField(el) {
  return !!el?.matches?.('.garage-panel input[type="text"], .garage-panel input[type="search"], .garage-panel textarea') &&
    !el.matches(":disabled") && !el.readOnly
}
function requestStudioTyping(active, force=false) {
  if (!force && studioTypingRequested===active) return
  studioTypingRequested=active
  // Prefer the game engine function through the existing Lua bridge.
  void command(`setStudioTyping(${active})`).catch(()=>{})
  // Some embedded builds expose the native method directly instead.
  try { if (typeof window.beamng?.setCEFTyping==="function") window.beamng.setCEFTyping(active) } catch {}
}
function onStudioFieldFocus(event) {
  if (!isStudioTextField(event.target)) return
  studioTextField=event.target
  requestStudioTyping(true,true)
}
function onStudioFieldPointer(event) {
  if (!isStudioTextField(event.target)) return
  studioTextField=event.target
  requestStudioTyping(true,true)
  if (document.activeElement!==event.target) event.target.focus({preventScroll:true})
}
function onStudioFieldClick(event) {
  if (!isStudioTextField(event.target)) return
  studioTextField=event.target
  if (document.activeElement!==event.target) event.target.focus({preventScroll:true})
  requestStudioTyping(true,true)
}
function onStudioFieldBlur(event) {
  if (event.target!==studioTextField) return
  // Moving directly between text fields should not disable typing.
  if (isStudioTextField(event.relatedTarget)) {
    studioTextField=event.relatedTarget
    return
  }
  studioTextField=null
  requestStudioTyping(false)
}
function onStudioFieldKey(event) {
  if (isStudioTextField(event.target)) event.stopPropagation()
}
function releaseStudioTyping() {
  if (studioTextField && document.activeElement===studioTextField) studioTextField.blur()
  studioTextField=null
  requestStudioTyping(false)
}
function editPlate(event) {
  const text=event.target.value.toUpperCase().replace(/[^A-Z0-9 +\-]/g,"").slice(0,10)
  event.target.value=text
  if (garageDraft.value) garageDraft.value.plate=text
}
async function saveCurrentPlate() {
  const draft=garageDraft.value
  if (!draft || garageBusy.value || draft.customPlate===false) return
  const text=draft.plate || ""
  garageSaving.value=true
  garageMessage.value=""
  try {
    const data=await command(`savePlate(${serialize(text)})`)
    if (!data?.saved) throw new Error("Plate not saved")
    if (garageDraft.value===draft) draft.plate=data.plate || ""
    garageMessage.value=data.live ? "License plate updated." : "Plate saved. Rendering may require a vehicle reload."
  } catch {
    garageMessage.value="License plate could not be saved."
  } finally { garageSaving.value=false }
}
async function togglePlateMode(enabled) {
  const draft=garageDraft.value
  if (!draft || garageBusy.value) return
  const previous=draft.customPlate!==false
  draft.customPlate=enabled
  garageSaving.value=true
  garageMessage.value=""
  const observed=lastCarEvent
  try {
    const result=await command(`setCustomPlate(${enabled})`)
    if (!result?.saved || result.customPlate!==enabled) throw new Error("Plate style not saved")
    if (observed===lastCarEvent) setGarageSwitching(!!result.switching)
    garageMessage.value=result.switching && garageSwitching.value ? "Reloading vehicle with the original plate…" :
      !result.live ? "Plate style saved. Restart BeamNG to apply it." :
      enabled ? "AfterNine plate enabled." : "Original plate enabled."
  } catch {
    if (garageDraft.value===draft) draft.customPlate=previous
    garageMessage.value="Plate style could not be saved."
  } finally { garageSaving.value=false }
}
async function toggleCarStats(enabled) {
  const draft=garageDraft.value
  if (!draft || garageBusy.value) return
  draft.showStats=enabled
  garageSaving.value=true
  garageMessage.value=""
  try {
    const data=await command(`setShowStats(${enabled})`)
    if (!data || data.showStats!==enabled) throw new Error("Stats not saved")
    acceptPresentation(data)
    garageMessage.value=enabled?"Car stats enabled.":"Car stats hidden."
  } catch {
    draft.showStats=!enabled
    garageMessage.value="Car stats setting could not be saved."
  } finally { garageSaving.value=false }
}

function updatePhase(state) {
  if (!alive || typeof state !== "string") return
  phase.value = state
  if (state === "ready") {
    command("getVehicleLabel()").then(label => {
      if (alive && phase.value === "ready") vehicleLabel.value = typeof label === "string" ? label : ""
    })
  } else {
    vehicleLabel.value = ""
  }
  if (state === "unavailable") pending.value = false
}

function onStatus(state) {
  lastStatusEvent += 1
  updatePhase(state)
}

function loadPaintSlots(paints) {
  advancedOpen.value = [false, false, false]
  const values=bridgeArray(paints)
  return Array.from({ length: 3 }, (_, i) => ({ ...factoryPaint(), ...values[i] }))
}

function setGarageSwitching(switching) {
  clearTimeout(garageSwitchTimer)
  garageSwitching.value = switching
  if (switching) {
    // Allow the engine's ten-second timeout to return first.
    garageSwitchTimer = setTimeout(() => {
      garageSwitching.value = false
      garageMessage.value = "The showroom did not confirm the car switch."
    }, 12000)
  }
}

function onGarageCarChanged(label, model, palette, configId, paints, colors) {
  clearTimeout(paintTimer)
  paintTimer = null
  paintRevision++
  lastCarEvent += 1
  setGarageSwitching(false)
  if (typeof label === "string") {
    vehicleLabel.value = label
    void refreshLook()
    currentModel.value = model || ""
    factoryPalette.value = bridgeArray(palette)
    if (garageDraft.value) {
      garageDraft.value.paintVehicleId = configId
      garageDraft.value.paints = loadPaintSlots(paints)
      defaultColors.value = bridgeArray(colors)
      syncWheel()
    }
    garageMessage.value = "Now showing " + label + "."
  } else {
    garageMessage.value = "Settings saved, but the car could not be switched."
  }
}

function select(index) {
  selected.value = index
}

async function activate(item) {
  if (pending.value) return
  if (item.garage) {
    if (phase.value === "ready") await openGarage()
    return
  }
  clearTimeout(openTimer)
  if (!item.route) {
    lua.quit()
    return
  }
  pending.value = true
  try {
    await lua.extensions.ui_router.navigate(item.route)
  } finally {
    if (alive) pending.value = false
  }
}

async function openGarage() {
  releaseStudioTyping()
  showModels()
  garageDraft.value = null
  garageMessage.value = ""
  garageOpen.value = true
  command("setStudioPanelOpen(true)")
  await nextTick()
  garageBack.value?.focus()
  try {
    const data = await command("getGarageOptions()")
    if (!garageOpen.value) return
    if (!data?.settings) throw new Error("Missing garage settings")
    garageCatalogue.value = bridgeArray(data.catalogue)
    garageRecent.value = bridgeArray(data.recent)
    currentModel.value = data.currentModel || ""
    factoryPalette.value = bridgeArray(data.factoryPalette)
    garageTracks.value = trackArray(data.tracks)
    garageLocations.value = bridgeArray(data.locations)
    cameraGroups.value = bridgeArray(data.cameraGroups)
    cameraGroupId.value = data.settings.camera==="director"?"director":""
    pointIndex.value=0
    if (garageTab.value==="Presets") void listProfiles()
    activeGarageLocation.value = data.activeLocation || ""
    garageReverbKey.value = data.reverbKey || ""
    zoneBBackgrounds.value = bridgeArray(data.zoneBBackgrounds)
    setGarageSwitching(!!data.switching)
    const paints = loadPaintSlots(data.settings.paints)
    garageDraft.value = {
      logoMode: "afternine", editSpeed: 80,
      depth:0, beatSync:false, idle:true, idleDelay:30, plate:"", customPlate:true, accent:"#ffd270", showStats:false, directorLens:34,
      ...data.settings, director:bridgeArray(data.settings.director), paints, pool: bridgeArray(data.settings.pool),
    }
    accentHexDraft.value=normalizedAccent(garageDraft.value.accent) || "#FFD270"
    syncAccentWheel(accentHexDraft.value)
    defaultColors.value = bridgeArray(data.defaultColors)
    if (!acceptPresentation(data.presentation)) void refreshLook()
    syncWheel()
  } catch {
    if (garageOpen.value) garageMessage.value = "Garage settings could not be loaded."
  }
}

async function switchZoneBBackground(index) {
  if (garageBusy.value || activeGarageLocation.value !== "legacyZoneB") return
  garageSaving.value = true
  garageMessage.value = ""
  try {
    const changed = await command(`switchZoneBBackground(${serialize(index)})`)
    if (!Number.isInteger(changed)) throw new Error("Missing background")
    garageDraft.value.zoneBBackground = changed
  } catch {
    garageMessage.value = "Background could not be switched."
  } finally {
    garageSaving.value = false
  }
}

function closeGarage() {
  if (!garageOpen.value) return
  releaseStudioTyping()
  stopPreview()
  sendPaint()
  showModels()
  garageOpen.value = false
  command("setStudioPanelOpen(false)")
  void refreshLook()
  nextTick(() => buttons[selected.value]?.focus({ preventScroll: true }))
}

async function saveMusic(track) {
  const draft = garageDraft.value
  if (!draft || garageBusy.value) return
  const previousTrack = draft.track
  if (track !== undefined) draft.track = track
  const { volume, spatialMusic, ambience } = draft
  const reverbLevel = garageReverbKey.value ? draft[garageReverbKey.value] : 0
  const options = { track: draft.track, volume, reverbLevel, spatialMusic, ambience }
  garageSaving.value = true
  garageMessage.value = ""
  try {
    const saved = await command(`saveMusicOptions(${serialize(options)}, ${track !== undefined})`)
    if (saved !== true) throw new Error("Missing music save confirmation")
  } catch {
    draft.track = previousTrack
    garageMessage.value = "Music settings could not be saved."
  } finally {
    garageSaving.value = false
  }
}

async function saveGarage(carOnly = false, redraw = false) {
  sendPaint()
  if (!carOnly && (garageTab.value === "Presets" || garageTab.value === "Music" || garageTab.value === "Paint")) return
  if (!garageDraft.value || garageBusy.value) return
  if (!carOnly && garageDraft.value.paints.some(({ hex }) => hex && !/^#[0-9A-Fa-f]{6}$/.test(hex))) {
    garageMessage.value = "Use a six-digit HEX color, such as #2F5278."
    return
  }
  if (!carOnly && garageTab.value==="Extras") {
    const hex=normalizedAccent(accentHexDraft.value)
    if (!hex) {
      garageMessage.value="Enter a six-digit HEX color, for example #84BAFF."
      return
    }
    garageDraft.value.accent=hex
    accentHexDraft.value=hex
  }
  garageSaving.value = true
  garageMessage.value = ""
  const observed = lastCarEvent
  try {
    await sendPaint()
    const result = await command(`saveGarageOptions(${serialize(garageDraft.value)}, ${carOnly}, ${redraw})`)
    if (result?.unsafe) {
      garageMessage.value="Path too close to the car or a wall. Increase distance or adjust the height."
      return
    }
    if (result?.saved && !carOnly) {
      clearTimeout(pointTimer)
      previewing=false
      void refreshLook()
    }
    if (observed !== lastCarEvent) return
    setGarageSwitching(!!result?.switching)
    if (garageSwitching.value) return
    garageMessage.value = result?.saved
      ? (result.live && !result.locationPending ? "Settings saved." : "Settings saved. Restart BeamNG to apply pending changes.")
      : "Settings could not be saved."
  } catch {
    garageMessage.value = "Settings could not be saved."
  } finally {
    garageSaving.value = false
  }
}

function onKey(event) {
  if (!visible.value || garageOpen.value) return
  if (event.key !== "ArrowDown" && event.key !== "ArrowUp") return
  if (event.target !== document.body && !buttons.includes(event.target)) return
  event.preventDefault()
  event.stopPropagation()
  const delta = event.key === "ArrowDown" ? 1 : -1
  const index = selected.value < 0 && delta < 0 ? items.length - 1 : (selected.value + delta + items.length) % items.length
  buttons[index]?.focus()
}

function onEscape(event) {
  if (event.key !== "Escape" || !visible.value || !garageOpen.value) return
  event.preventDefault()
  event.stopImmediatePropagation()
  if (!event.repeat && !garageSaving.value) closeGarage()
}

function onStudioUiNav(event) {
  const { name, value } = event.detail || {}
  if ((name !== "menu" && name !== "back") || !visible.value || !garageOpen.value) return
  event.preventDefault()
  event.stopImmediatePropagation()
  onStudioNavigation(name, value)
}

function onStudioNavigation(name, value) {
  if ((name === "menu" || name === "back") && value === 1 && visible.value && garageOpen.value && !garageSaving.value) {
    closeGarage()
  }
}

function scheduleGarage(delay, retries) {
  openTimer = setTimeout(async () => {
    if (!alive || !visible.value || pending.value || phase.value !== "idle") return
    const observed = lastStatusEvent
    const state = await command("open()")
    if (!alive || lastStatusEvent !== observed) return
    if (state === "idle" && retries > 0) {
      scheduleGarage(500, retries - 1)
    } else {
      updatePhase(!state || state === "idle" ? "unavailable" : state)
    }
  }, delay)
}

watch(visible, async value => {
  document.documentElement.classList.toggle("after-nine-main-active", value)
  if (value) document.documentElement.classList.remove("after-nine-starting")
  clearTimeout(openTimer)
  if (!value) {
    closeGarage()
    setGarageSwitching(false)
    if (route.name !== "menu") pending.value = false
    return
  }
  await nextTick()
  if (!alive || !visible.value) return
  selected.value = -1
  if (phase.value === "idle") scheduleGarage(0, 16)
}, { immediate: true })

watch(garageTab, (next, previous) => {
  releaseStudioTyping()
  if (previous==="Camera") stopPreview()
  confirmProfile.value=""
  if (next==="Presets") void listProfiles()
  if (previous === "Paint") sendPaint()
})

onMounted(async () => {
  for (const name of activityEvents) window.addEventListener(name,activity,{capture:true, passive:false})
  window.addEventListener("keydown", onEscape, true)
  window.addEventListener("keydown", onKey, true)
  window.addEventListener("ui_nav", onStudioUiNav, true)
  events.on("UINavigation", onStudioNavigation)
  events.on("AfterNineStartupStatus", onStatus)
  events.on("AfterNinePresentationChanged", onPresentationChanged)
  events.on("AfterNineCameraDip", onCameraDip)
  events.on("AfterNineWakeMenu", wakeIdle)
  window.addEventListener("blur",resetPhotoKeys)
  window.addEventListener("blur",releaseStudioTyping)
  events.on("AfterNinePhotoShortcut",enginePhotoShortcut)
  events.on("AfterNinePaintSaveFailed", onPaintSaveFailed)
  events.on("AfterNineGarageCarChanged", onGarageCarChanged)
  const observed = lastStatusEvent
  const state = await command("getStatus()")
  if (lastStatusEvent === observed) updatePhase(state || "unavailable")
})

onBeforeUnmount(() => {
  releaseStudioTyping()
  for (const name of activityEvents) window.removeEventListener(name,activity,true)
  clearTimeout(idleTimer)
  clearTimeout(pointTimer)
  document.documentElement.classList.remove("an-clean")
  if (presentation.value!=="menu" || previewing) void command('setPresentation("menu")')
  setBeatAnalysis(false)
  sendPaint()
  alive = false
  window.removeEventListener("keydown", onEscape, true)
  window.removeEventListener("keydown", onKey, true)
  window.removeEventListener("ui_nav", onStudioUiNav, true)
  events.off("UINavigation", onStudioNavigation)
  if (garageOpen.value) command("setStudioPanelOpen(false)")
  clearTimeout(openTimer)
  clearTimeout(garageSwitchTimer)
  document.documentElement.classList.remove("after-nine-main-active")
  events.off("AfterNineStartupStatus", onStatus)
  events.off("AfterNinePresentationChanged", onPresentationChanged)
  events.off("AfterNineCameraDip", onCameraDip)
  events.off("AfterNineWakeMenu", wakeIdle)
  window.removeEventListener("blur",resetPhotoKeys)
  window.removeEventListener("blur",releaseStudioTyping)
  events.off("AfterNinePhotoShortcut",enginePhotoShortcut)
  events.off("AfterNinePaintSaveFailed", onPaintSaveFailed)
  shotTransition?.cancel()
  events.off("AfterNineGarageCarChanged", onGarageCarChanged)
})
</script>

<style>
html.after-nine-main-active .mainmenu-container,
html.after-nine-main-active .app-infobar-wrapper {
  visibility: hidden;
}

.after-nine {
  --an-ink: #e8ebee;
  --an-key: #ffd270;
  position: fixed;
  z-index: 9800;
  inset: 0;
  display: grid;
  grid-template-rows: auto minmax(0, 1fr) auto;
  overflow: hidden;
  padding: clamp(24px, 5vh, 68px) clamp(22px, 5.2vw, 100px);
  color: var(--an-ink);
  font-family: "Overpass", Arial, sans-serif;
  background: #10161b;
  pointer-events: auto;
  user-select: none;
}

.after-nine-live { background: transparent; }

.after-nine-camera-shade {
  position: absolute;
  inset: 0;
  pointer-events: none;
  opacity: 0;
  background: #080b0f;
}

.after-nine-brand, .after-nine-actions, .after-nine-footer {
  position: relative;
  animation: after-nine-menu-in .34s ease both;
}

@keyframes after-nine-menu-in { from { opacity: 0; } to { opacity: 1; } }

.after-nine-scene {
  position: absolute;
  inset: 0;
  pointer-events: none;
  overflow: hidden;
  background: radial-gradient(ellipse at 68% 47%, #283741, #11181e 61%, #090c0f 90%);
}

.an-native-logo {
  display:flex;
  align-items:center;
  width:min(61.73vw, 1058px, 124.94vh);
  aspect-ratio:2048 / 209;
  color:#fff;
}
.an-native-logo img {
  display:block;
  width:100%;
  height:100%;
  object-fit:contain;
  object-position:left center;
}
.an-brand-menu { width:min(100%, 24rem); border:1px solid #53616b; background:#141c22; }
.an-brand-menu summary, .an-brand-menu button {
  display:flex; align-items:center; justify-content:space-between; width:100%; box-sizing:border-box;
  background:transparent; color:var(--an-ink); padding:.58rem .8rem; font:inherit; font-weight:600;
  cursor:pointer; border:0; text-align:left; list-style:none;
}
.an-brand-menu summary { background:#202a31; }
.an-brand-menu summary::-webkit-details-marker { display:none; }
.an-brand-menu summary::after { content:""; width:.5rem; height:.5rem; border:solid currentColor; border-width:0 2px 2px 0; transform:rotate(45deg); margin:-.2rem .25rem 0 .75rem; }
.an-brand-menu[open] summary::after { transform:rotate(225deg); margin-top:.2rem; }
.an-brand-menu button[aria-pressed="true"] { color:var(--an-key); }
.an-brand-menu button[aria-pressed="true"]::after { content:"✓"; }
.an-brand-menu button:hover, .an-brand-menu summary:hover { background:#2b3841; }
.an-brand-menu :focus-visible { outline:2px solid var(--an-key); outline-offset:-2px; }
.an-native-logo.an-logo-black { filter:brightness(0); }
.an-native-logo.an-logo-white {
  filter:brightness(0) invert(1);
}
.an-native-logo > span i { color:#ff6500; }
.an-native-logo > span {
  color:#fff;
  font:700 clamp(24px, 4vw, 65px)/1.1 "Overpass", Arial, sans-serif;
}
.after-nine-brand h1 {
  margin: .13em 0 0;
  font-size: clamp(52px, 7.7vw, 145px);
  font-weight: 900;
  line-height: .96;
  letter-spacing: -.08em;
  text-shadow: 0 0.045em .22em rgba(0, 0, 0, .35);
}

.after-nine-brand h1 span { color: var(--an-key); }
.after-nine-brand h1 .after-nine-plus {
  display: inline-block;
  margin-left: .1em;
  font-size: .56em;
  vertical-align: .28em;
}

.after-nine-actions {
  grid-area: 2 / 1;
  align-self: center;
  display: grid;
  width: clamp(170px, 22vw, 360px);
  min-height: 0;
  max-height: 100%;
  overflow-y: auto;
  overscroll-behavior: contain;
  padding: 18px 0;
}

.after-nine-actions-hidden { visibility: hidden; }

.after-nine button {
  color: inherit;
  border: 0;
  font-family: inherit;
  cursor: pointer;
}

.after-nine-actions button {
  display: flex;
  align-items: center;
  justify-content: space-between;
  min-height: clamp(34px, 6.6vh, 68px);
  border-bottom: 1px solid rgba(208, 221, 227, .18);
  padding: .35em .72em;
  background: rgba(15, 21, 25, .48);
  text-align: left;
  font-size: clamp(16px, 2vw, 30px);
  font-weight: 700;
  transition: background-color .17s ease, color .17s ease;
}

.after-nine-actions button > span:last-child {
  color: var(--an-key);
  font: 400 .72em/1 Consolas, monospace;
}

.after-nine-actions button:not(:disabled):hover {
  background: var(--an-key);
  color: #141615;
}

.after-nine-actions button:not(:disabled):hover > span:last-child { color: #141615; }
.after-nine .after-nine-studio-accent { color: var(--an-key); }
.after-nine-actions .after-nine-studio:not(:disabled):hover {
  color: var(--an-ink);
  background: #392e1c;
  box-shadow: inset 3px 0 var(--an-key);
}
.after-nine-actions .after-nine-studio:not(:disabled):hover > span:last-child { color: var(--an-key); }
.after-nine-actions button:focus-visible { outline: 1px solid var(--an-key); outline-offset: -2px; }
.after-nine button:disabled { cursor: wait; }

.after-nine-footer {
  --an-player-heading-height: 1.8rem;
  --an-player-timeline-height: max(.85rem, .984em);
  --an-player-row-gap: .45rem;
  grid-row: 3;
  box-sizing: content-box;
  display: flex;
  justify-content: space-between;
  gap: 1.25rem;
  align-items: center;
  min-height: max(3.25em, calc(var(--an-player-heading-height) + var(--an-player-timeline-height) + var(--an-player-row-gap)));
  border-top: 1px solid rgba(210, 221, 225, .25);
  padding-top: 1em;
  font: 500 clamp(10px, 1.08vw, 16px)/1.2 Consolas, monospace;
  letter-spacing: .11em;
  text-transform: uppercase;
}

.after-nine-footer p { margin: 0; }
.after-nine-footer .after-nine-car, .after-nine-footer .after-nine-status { margin-inline-start: auto; text-align: right; }
.after-nine-car { color: var(--an-key); }
.after-nine-player ~ .after-nine-car {
  align-self: flex-start;
  display: flex;
  align-items: center;
  min-height: 1.8rem;
}
.after-nine-player {
  width: min(390px, 62%);
  min-width: 0;
  display: grid;
  grid-template-rows: var(--an-player-heading-height) var(--an-player-timeline-height);
  gap: var(--an-player-row-gap);
  text-transform: none;
  letter-spacing: .03em;
}
.after-nine-player-heading, .after-nine-player-controls, .after-nine-timeline {
  display: flex;
  align-items: center;
  gap: .5rem;
  min-width: 0;
}
.after-nine-player-controls { flex: 0 0 auto; margin-inline-start: auto; gap: .2rem; }
.after-nine-player-controls button {
  display: grid;
  place-items: center;
  width: 1.8rem;
  height: 1.8rem;
  padding: 0;
  color: var(--an-ink);
  background: transparent;
  border: 1px solid transparent;
  border-radius: .3rem;
  font: inherit;
  cursor: pointer;
}
.after-nine-player-controls button:hover, .after-nine-player-controls button:focus-visible {
  border-color: var(--an-key);
  color: var(--an-key);
}
.after-nine-player-controls button:disabled { opacity: .35; cursor: default; }
.after-nine-player-controls .after-nine-repeat-toggle { font-size: 1.15em; }
.after-nine-player-controls .after-nine-repeat-toggle[aria-pressed="true"] { color: var(--an-key); }
.after-nine-repeat-toggle sup { font-size: .55em; }
.after-nine-play-icon {
  width: 0;
  height: 0;
  border-block: 5px solid transparent;
  border-inline-start: 8px solid currentColor;
}
.after-nine-pause-icon {
  box-sizing: border-box;
  width: 9px;
  height: 10px;
  border-inline: 3px solid currentColor;
}
.after-nine-track { overflow: hidden; white-space: nowrap; text-overflow: ellipsis; }
.after-nine-meter {
  display: flex;
  align-items: center;
  flex: 0 0 auto;
  gap: 2px;
  height: .85rem;
  color: var(--an-key);
}
.after-nine-meter i { width: 2px; height: 100%; background: currentColor; transform: scaleY(.3); }
.after-nine-meter-active i { animation: after-nine-meter .95s ease-in-out infinite alternate; }
.after-nine-meter-active i:nth-child(2) { animation-delay: -.55s; }
.after-nine-meter-active i:nth-child(3) { animation-delay: -.25s; }
@keyframes after-nine-meter { from { transform: scaleY(.25); } to { transform: scaleY(1); } }
.after-nine-song-enter-active, .after-nine-song-leave-active { transition: opacity .16s ease, transform .16s ease; }
.after-nine-song-enter-from { opacity: 0; transform: translateY(3px); }
.after-nine-song-leave-to { opacity: 0; transform: translateY(-3px); }
.after-nine-timeline {
  color: #b7c1ca;
  font-size: .82em;
  font-variant-numeric: tabular-nums;
}
.after-nine-timeline, .after-nine-player-controls {
  opacity: 0;
  visibility: hidden;
  pointer-events: none;
  transition: opacity .16s ease, visibility .16s;
}
.after-nine-player:is(:hover, :focus-visible, :has(:focus-visible)) .after-nine-timeline,
.after-nine-player:is(:hover, :focus-visible, :has(:focus-visible)) .after-nine-player-controls {
  opacity: 1;
  visibility: visible;
  pointer-events: auto;
}
.after-nine-timeline input {
  appearance: none;
  flex: 1;
  min-width: 0;
  height: .85rem;
  margin: 0;
  background: transparent;
  cursor: pointer;
}
.after-nine-timeline input::-webkit-slider-runnable-track {
  height: 3px;
  border-radius: 2px;
  background: linear-gradient(to right, var(--an-key) var(--played), #4a535b var(--played));
}
.after-nine-timeline input::-webkit-slider-thumb {
  appearance: none;
  width: 9px;
  height: 9px;
  margin-top: -3px;
  border-radius: 50%;
  background: var(--an-key);
}
.after-nine-timeline input:focus-visible { outline: 1px solid var(--an-key); outline-offset: 3px; }
.after-nine-audio-unlock {
  padding: 0;
  background: none;
  border: 0;
  color: var(--an-key);
  font: inherit;
  cursor: pointer;
}
.garage-form .garage-music { display: grid; gap: .85rem; padding: 1rem; }
.garage-music-settings {
  display: grid;
  gap: .95rem;
  padding: 1rem 1.15rem;
  background: #192127;
  border: 1px solid #39434c;
  border-radius: .4rem;
}
.garage-form .garage-music-slider {
  display: grid;
  grid-template-columns: minmax(4rem, auto) minmax(3rem, 1fr) 3.35em;
  gap: .75rem;
  justify-content: initial;
  min-height: 1.55rem;
}
.garage-music-slider input { margin: 0; width: 100%; }
.garage-music-slider output { text-align: right; font-variant-numeric: tabular-nums; }
.garage-music-switches {
  display: flex;
  flex-wrap: wrap;
  gap: .75rem 1.6rem;
  border-top: 1px solid #39434c;
  padding-top: .95rem;
}
.garage-music-library-heading {
  display: flex;
  justify-content: space-between;
  align-items: center;
  margin-top: .55rem;
}
.garage-music-library-heading h3 { margin: 0; font-size: 1.05em; color: var(--an-key); }
.garage-music-library {
  max-height: clamp(10rem, 30vh, 18rem);
  overflow-y: auto;
  list-style: none;
  padding: 0;
  margin: 0;
  border: 1px solid #39434c;
  border-radius: .35rem;
}
.garage-music-library li {
  display: grid;
  grid-template-columns: minmax(0, 1fr) 2rem 1.25rem;
  align-items: center;
  column-gap: .45rem;
  min-height: 2.45rem;
  padding: .4rem .8rem;
}
.garage-music-library li + li { border-top: 1px solid #39434c; }
.garage-music-library li:hover, .garage-music-library li:focus-within { background: #242f38; }
.garage-music-library li:has(input:checked) { box-shadow: inset 2px 0 var(--an-key); }
.garage-form .garage-music-library label { justify-content: flex-start; min-width: 0; }
.garage-music-library input { flex: 0 0 auto; margin: 0; }
.garage-music-library .garage-queue-button {
  padding: .05rem .25rem;
  border-color: transparent !important;
  color: var(--an-ink);
  background: transparent;
  font-size: 1.15em;
}
.garage-queue-position, .garage-music-library .garage-queue-button[aria-pressed="true"] { color: var(--an-key); }
.garage-queue-position { text-align: center; font-size: .75em; font-variant-numeric: tabular-nums; }
.garage-music-library .garage-queue-button:disabled { opacity: .35; cursor: default; }
.garage-music-help { color: #b7c1c9; font-size: .88em; }
.garage-music-help summary { cursor: pointer; width: fit-content; }
.garage-music-help summary:hover, .garage-music-help summary:focus-visible { color: var(--an-key); }
.garage-music-help p { margin-top: .45rem; }
@media (prefers-reduced-motion: reduce) {
  .after-nine-meter-active i { animation: none; transform: scaleY(.65); }
  .after-nine-song-enter-active, .after-nine-song-leave-active { transition: none; }
  .after-nine-timeline, .after-nine-player-controls { transition: none; }
}
.garage-backdrop {
  z-index: 1;
  grid-area: 2 / 1;
  display: grid;
  grid-template-rows: minmax(0, 1fr);
  justify-items: start;
  align-items: start;
  min-height: 0;
  margin-block: clamp(8px, 2vh, 26px);
}
.garage-panel {
  box-sizing: border-box;
  display: grid;
  grid-template-rows: auto minmax(0, 1fr) auto;
  gap: .75rem;
  width: min(100%, clamp(32rem, 43vw, 56rem));
  height: min(100%, 46rem);
  min-height: 0;
  padding: clamp(10px, 2vh, 24px);
  border: 1px solid #485058;
  background: #11171c;
  color: var(--an-ink);
}
.garage-catalogue-tools { display: flex; flex-wrap: wrap; align-items: center; gap: .45rem; }
.garage-search { flex: 1 1 12rem; min-width: 0; padding: .5rem; border: 1px solid #485058; background: #202a31; color: inherit; }
.garage-catalogue { padding-bottom: .25rem; }
.garage-catalogue h3 { margin: .7rem 0 .35rem; font-size: .95em; color: var(--an-key); }
.garage-vehicle-grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(min(100%, 8.5rem), 1fr)); gap: .45rem; }
.garage-vehicle-card {
  display: grid;
  grid-template-rows: auto 1fr;
  gap: .35rem;
  min-width: 0;
  min-height: 3rem;
  padding: .25rem;
  background: #202a31;
  border: 1px solid #485058 !important;
  text-align: left;
  line-height: 1.15;
}
.garage-vehicle-card[aria-pressed="true"], .garage-vehicle-card:focus-visible { border-color: var(--an-key) !important; color: var(--an-key); }
.garage-vehicle-card img { width: 100%; aspect-ratio: 16 / 9; object-fit: cover; background: #151d23; }
.garage-vehicle-card span { padding: .1rem .25rem .25rem; overflow-wrap: anywhere; }
.garage-vehicle-card small { color: #b7c1c9; }
.garage-heading {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 1rem;
}
.garage-heading h2 { margin: 0; font-size: clamp(1.6rem, 3vw, 2.5rem); }
.garage-wordmark { font-weight: 900; letter-spacing: -.08em; }
.garage-wordmark-plus { margin-inline-start: .12em; font-size: .64em; vertical-align: .24em; }
.garage-form {
  display: grid;
  grid-template-rows: auto minmax(0, 1fr);
  gap: .75rem;
  min-height: 0;
}
.garage-content {
  min-height: 0;
  overflow: auto;
  overscroll-behavior: contain;
  scrollbar-gutter: stable;
}

/* Keep the scene and camera pages independent of the scrolling catalogue.
   The footer owns the only bottom rule. */
.garage-stage {
  container: studio-stage / size;
  background: #11171c;
  scrollbar-gutter: auto;
  overflow-x: hidden;
  overflow-anchor: none;
}
.garage-form .garage-showroom,
.garage-form .garage-cameras {
  margin: 0;
  padding: 0;
  min-inline-size: 0;
  border: 0;
  gap: 0;
}
.garage-cameras .garage-showroom-group {
  padding: 2px 0;
  gap: 10px;
  grid-template-columns: minmax(0, 1fr);
}
.garage-camera-control output { min-width: 5ch; text-align: right; }
@media (max-width: 1250px) {
  .garage-form > .garage-tabs .garage-button { padding-inline: .5rem; }
}
.garage-showroom-group {
  display: grid;
  gap: .65rem;
  padding-block: 1rem;
}
.garage-showroom-group + .garage-showroom-group {
  border-top: 1px solid #39434c;
}
.garage-camera-grid {
  display: grid;
  grid-template-columns: repeat(auto-fit, minmax(min(100%, 12rem), 1fr));
  grid-auto-rows: 1fr;
  gap: 7px;
}
.garage-form .garage-camera-option {
  box-sizing: border-box;
  min-width: 0;
  justify-content: flex-start;
  align-items: flex-start;
  gap: 10px;
  padding: 8px 10px;
  background: #192127;
  border: 1px solid #39434c;
  cursor: pointer;
}
.garage-camera-option input { flex: none; margin: 3px 0 0; }
.garage-camera-option span { display: grid; min-width: 0; gap: 2px; line-height: 1.25; overflow-wrap: anywhere; }
.garage-camera-option small { color: #b7c1c9; line-height: 1.25; }
@supports (line-height: round(nearest, 1em, 1px)) {
  .garage-camera-option span, .garage-camera-option small { line-height: round(nearest, 1.25em, 1px); }
}
.garage-camera-option:has(input:checked) { border-color: var(--an-key); color: var(--an-key); }
/* Leave room for all three rows on shorter screens. The full description
   is also available on hover when only the names fit. */
@container studio-stage (min-width: 420px) {
  .garage-camera-grid { grid-template-columns: repeat(3, minmax(0, 1fr)); }
}
@container studio-stage (max-width: 630px) or (max-height: 360px) {
  .garage-form .garage-camera-option { gap: 6px; padding: 7px; font-size: .9rem; }
  .garage-camera-option small { font-size: .8rem; }
  .garage-camera-grid { gap: 6px; }
  .garage-cameras .garage-showroom-group { gap: 7px; }
  .garage-form .garage-camera-control { padding: 6px 8px; }
  .garage-showroom-group { padding-block: 9px; gap: 8px; }
}
@container studio-stage (max-height: 300px) or ((max-width: 630px) and (max-height: 385px)) or (max-width: 419px) {
  .garage-camera-option small { display: none; }
  .garage-form .garage-camera-option { align-items: center; }
  .garage-camera-option input { margin-top: 0; }
  .garage-camera-control small { display: none; }
}
.garage-showroom-group h3 { margin: 0; color: var(--an-key); font-size: 1rem; }
.garage-switch { position: relative; display: inline-flex; cursor: pointer; }
.garage-switch input {
  position: absolute;
  inset: 0;
  width: 100%;
  height: 100%;
  margin: 0;
  opacity: 0;
  cursor: pointer;
}
.garage-switch-track {
  display: block;
  width: 2rem;
  height: 1.15rem;
  border-radius: 1rem;
  background: #4a535e;
  pointer-events: none;
}
.garage-switch-track::before {
  content: "";
  display: block;
  width: .9rem;
  height: .9rem;
  margin: .125rem;
  border-radius: 50%;
  background: var(--an-ink);
}
.garage-switch input:checked + .garage-switch-track { background: var(--an-key); }
.garage-switch input:checked + .garage-switch-track::before { transform: translateX(.85rem); background: #533500; }
.garage-switch input:focus-visible + .garage-switch-track { outline: 2px solid white; outline-offset: 3px; }
.garage-tabs { display: flex; flex-wrap: wrap; gap: .4rem; }
.garage-tabs .garage-button[aria-pressed="true"] { border-color: var(--an-key) !important; color: var(--an-key); }
.garage-paint-default[aria-pressed="true"] { border-color: var(--an-key) !important; color: var(--an-key); }
.garage-form fieldset { display: grid; gap: .5rem; border: 1px solid #485058; padding: .65rem .85rem; min-width: 0; }
.garage-form legend { color: var(--an-key); padding: 0 .4rem; font-weight: 700; }
.garage-form label { display: flex; align-items: center; justify-content: space-between; gap: .65rem; }
.garage-form .garage-paint { gap: 0; padding: 0 clamp(.85rem, 2vw, 1.5rem); }
.garage-paint-section { display: grid; gap: .8rem; padding-block: 1.05rem; }
.garage-paint-section + .garage-paint-section { border-top: 1px solid #39434c; }
.garage-paint-section h3 { margin: 0; color: var(--an-key); font-size: 1rem; }
.garage-paint-row { display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: .7rem; }
.garage-paint-palette {
  display: grid;
  grid-template-columns: repeat(auto-fill, minmax(2rem, 1fr));
  gap: .45rem;
}
.garage-paint-palette .garage-swatch { width: 100%; padding: 0; }
.garage-form .garage-paint-hex { justify-self: start; gap: .9rem; }
.garage-picker {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 1.1rem clamp(1.2rem, 3vw, 3rem);
}
.garage-color-wheel {
  position: relative;
  width: clamp(8rem, 16vh, 12rem);
  aspect-ratio: 1;
  border-radius: 50%;
  cursor: crosshair;
  touch-action: none;
  box-shadow: 0 0 0 1px #ffffff38;
  background: radial-gradient(circle closest-side, #fff, rgba(255,255,255,0)),
    conic-gradient(#f00, #ff0, #0f0, #0ff, #00f, #f0f, #f00);
}
.garage-color-wheel:focus-visible { outline: 2px solid var(--an-key); outline-offset: 5px; }
.garage-wheel-value { position: absolute; inset: 0; border-radius: 50%; background: black; pointer-events: none; }
.garage-wheel-cursor {
  position: absolute;
  width: .85rem;
  height: .85rem;
  transform: translate(-50%,-50%);
  border-radius: 50%;
  border: 2px solid white;
  box-shadow: inset 0 0 0 1px #0008, 0 0 0 1px #0009;
  pointer-events: none;
}
.garage-color-controls { display: grid; flex: 1 1 13rem; min-width: 0; max-width: 24rem; gap: .85rem; }
.garage-color-controls label { flex-wrap: wrap; }
.garage-color-controls input[type="range"] { width: 100%; margin: 0; }
.garage-color-chip { width: 2rem; height: 2rem; border: 1px solid #ffffff55; border-radius: 50%; }
.garage-camera-control { background: #192127; border: 1px solid #39434c; padding: .65rem .8rem; }
.garage-camera-control small { margin-left: .6rem; color: #b7c1c9; }
.garage-camera-control input[type="range"] { flex: 1; min-width: 4rem; }
.garage-camera-control output, .garage-color-controls output { color: var(--an-key); font-variant-numeric: tabular-nums; }
.garage-form input { accent-color: var(--an-key); }
.garage-material { display: grid; grid-template-columns: repeat(auto-fit, minmax(min(100%, 12rem), 1fr)); gap: .6rem 1rem; }
.garage-material label { display: grid; gap: .25rem; }
.garage-material input { width: 100%; }
.garage-form input[type="text"] { width: 9ch; padding: .3rem .45rem; color: inherit; background: #202a31; border: 1px solid #66717b; }
.garage-choices { display: flex; flex-wrap: wrap; gap: .4rem; }
.garage-choices + .garage-choices { padding-top: .5rem; border-top: 1px solid #39434c; }
.garage-choices label { justify-content: flex-start; padding: .3rem .55rem; background: #202a31; border: 1px solid #485058; overflow-wrap: anywhere; }
.garage-choices label:has(input:checked) { border-color: var(--an-key); }
.garage-choices input { flex: 0 0 auto; margin: 0; }
.garage-draw { justify-self: start; }
.garage-note { margin: 0; font-size: .88em; color: #b7c1c9; }
.garage-note code { overflow-wrap: anywhere; }
.garage-button { padding: .48rem .85rem; border: 1px solid #8e98a1 !important; color: var(--an-ink); background: #202a31; font: inherit; font-weight: 700; }
.garage-swatch { width: 2rem; min-height: 2rem; background: var(--paint); }
.garage-swatch[aria-pressed="true"] { outline: 2px solid var(--an-key); outline-offset: -3px; }
.after-nine .garage-save { justify-self: end; color: #10161b; background: var(--an-key); }
.garage-button:focus-visible { outline: 2px solid white; outline-offset: 3px; }
.garage-footer {
  display: grid;
  grid-template-columns: minmax(0, 1fr) auto;
  align-items: center;
  gap: .65rem;
  height: 2.5rem;
  border-top: 1px solid #39434c;
  padding-top: .55rem;
}
.garage-message { margin: 0; max-height: 100%; overflow: auto; font-size: .88em; overflow-wrap: anywhere; }

@media (max-height: 480px) {
  .after-nine { padding-block: 14px; }
  .after-nine-brand h1 { font-size: clamp(40px, 7vw, 64px); }
  .after-nine-actions { padding: 7px 0; }
  .after-nine-actions button { min-height: 30px; }
  .garage-panel { padding: .5rem; gap: .4rem; }
  .garage-form { gap: .4rem; }
}

@media (prefers-reduced-motion: reduce) {
  .after-nine-brand, .after-nine-actions, .after-nine-footer { animation: none; }
  .after-nine-actions button { transition: none; }
}

html.after-nine-showroom.an-clean body::before { opacity:0; }
html.after-nine-showroom body::before { transition:opacity .4s ease; }
.after-nine .after-nine-brand, .after-nine .after-nine-actions, .after-nine .after-nine-footer, .an-specs {
  transition: opacity .38s ease, visibility .38s;
}
/* Let the game manage the idle cursor. A fully transparent CEF surface
   can lose mouse hit testing, so retain one alpha step during Idle. */
.after-nine.after-nine-live { cursor:default; }
.after-nine.an-clean:not(.an-photo) { background:rgba(0,0,0,.004); }
.after-nine.an-photo { cursor:none; }
.after-nine.an-clean > :not(.after-nine-camera-shade) {
  animation:none; opacity:0; visibility:hidden; pointer-events:none;
}
.an-specs {
  position:absolute; right:5%; bottom:12%; display:flex; flex-wrap:wrap; gap:.9rem;
  padding:.55rem .85rem; background:rgba(9,15,20,.75); border-right:2px solid var(--an-key);
  color:var(--an-ink); font:600 clamp(12px,.93vw,17px) Consolas,monospace;
}
.garage-form > .garage-tabs .garage-button { flex:1 0 auto; padding-inline:clamp(.35rem,.55vw,.8rem); }
@media (max-width: 1410px) {
  .garage-form > .garage-tabs { gap:.3rem; }
  .garage-form > .garage-tabs .garage-button { font-size:.91em; padding-inline:.32rem; }
}
.garage-form .an-extras label input[type="text"] { width:14ch; font-family:Consolas,monospace; }
.garage-content { scrollbar-color:#63707b #11171c; scrollbar-width:thin; }
.garage-form .an-extras { padding:1rem; gap:.9rem; margin:0 0 1rem; }
.an-director { display:grid; gap:.45rem; }
.an-director .garage-camera-control span { width:7rem; }
.an-director .garage-camera-control output { min-width:6ch; }
.an-colors,.an-row { display:flex; align-items:center; gap:.5rem; flex-wrap:wrap; }
.an-row small, .an-row strong, .garage-form input.an-name { flex:1 1 10rem; overflow-wrap:anywhere; }
.an-profile { border-top:1px solid #39434c; padding-top:.85rem; }
.an-profile button { text-transform:capitalize; }
.an-colors .an-accent-swatch { width:1.55rem; height:1.55rem; padding:0; border-radius:50%; border:2px solid #11171c; cursor:pointer; }
.an-colors .an-accent-swatch[aria-pressed=true] { outline:2px solid var(--an-ink); }
 .an-accent-picker { display:grid; gap:.75rem; min-width:0; }
.an-accent-picker h3 { margin:0; font-size:1rem; color:var(--an-key); }
.an-accent-wheel-picker { gap:1rem; align-items:center; }
.an-accent-wheel { flex:0 0 auto; width:clamp(7.5rem,15vh,10rem); }
.an-accent-controls { flex:1 1 11rem; max-width:22rem; gap:.65rem; }
.an-apply-accent { justify-self:start; }
.an-extras .garage-note { line-height:1.4; }


.garage-panel input[type="text"], .garage-panel input[type="search"], .garage-panel textarea {
  user-select: text;
  -webkit-user-select: text;
  cursor: text;
  caret-color: var(--an-key);
}
.garage-panel input[type="text"]:focus, .garage-panel input[type="search"]:focus {
  outline: 1px solid var(--an-key);
  outline-offset: 1px;
}
.an-plate-label { flex: 1 1 12rem; }
.an-stats-preview {
  display:flex;
  flex-wrap:wrap;
  gap:.5rem 1rem;
  color:var(--an-ink);
  padding:.55rem .75rem;
  background:#202a31;
  font:500 .85em Consolas,monospace;
  border-left:2px solid var(--an-key);
}
</style>
