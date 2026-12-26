function delayLine(sampleRate, milliseconds) {
  const buffer = new Float32Array(Math.max(1, Math.round(sampleRate * milliseconds / 1000)))
  let index = 0
  return {
    read: () => buffer[index],
    write(value) {
      buffer[index] = value
      index = (index + 1) % buffer.length
    },
  }
}

export const garageDryGain = 0.82
export const garageWetGain = 0.72

// Slightly different delay times on each side give the reflections stereo width.
export function createGarageReflection(sampleRate, channel) {
  const predelay = delayLine(sampleRate, channel ? 27 : 20)
  const combs = (channel ? [30.9, 38.3, 42.7, 46.1] : [29.7, 37.1, 41.1, 43.7]).map(ms => ({
    line: delayLine(sampleRate, ms),
    feedback: Math.pow(0.001, ms / 2400),
    filtered: 0,
  }))
  const diffusers = [5.1, 1.8, 8.3].map(ms => delayLine(sampleRate, ms))
  const damping = 1 - Math.exp(-2 * Math.PI * 5200 / sampleRate)
  let bass = 0
  const bassFilter = 1 - Math.exp(-2 * Math.PI * 140 / sampleRate)

  return sample => {
    const delayed = predelay.read()
    predelay.write(sample)
    bass += bassFilter * (delayed - bass)
    let reflection = 0
    for (const comb of combs) {
      const echo = comb.line.read()
      comb.filtered += damping * (echo - comb.filtered)
      comb.line.write(delayed - bass + comb.filtered * comb.feedback)
      reflection += echo * 0.25
    }
    for (const diffuser of diffusers) {
      const echo = diffuser.read()
      const output = echo - 0.55 * reflection
      diffuser.write(reflection + 0.55 * output)
      reflection = output
    }
    return reflection
  }
}

export function garageImpulse(context) {
  const rate = context.sampleRate
  const impulse = context.createBuffer(2, Math.ceil(rate * 2.65), rate)
  for (let side = 0; side < 2; side++) {
    const render = createGarageReflection(rate, side)
    const data = impulse.getChannelData(side)
    for (let i = 0; i < data.length; i++) data[i] = render(i === 0 ? 1 : 0)
  }
  return impulse
}
