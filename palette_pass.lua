local function pass(input,env)
  for cand in input:iter() do yield(cand) end
end
return pass
